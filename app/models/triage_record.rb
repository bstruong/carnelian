# frozen_string_literal: true

class TriageRecord < ApplicationRecord
  belongs_to :email_message
  belongs_to :email_account

  STATUS_PENDING_APPROVAL = "pending_approval"
  STATUS_AUTO_LABELED = "auto_labeled"
  STATUS_APPROVED = "approved"
  STATUS_REJECTED = "rejected"
  STATUS_USER_CORRECTED = "user_corrected"

  STATUSES = [
    STATUS_PENDING_APPROVAL,
    STATUS_AUTO_LABELED,
    STATUS_APPROVED,
    STATUS_REJECTED,
    STATUS_USER_CORRECTED
  ].freeze

  QUEUE_OPEN = "open"
  QUEUE_SNOOZED = "snoozed"
  QUEUE_DONE = "done"
  QUEUE_DISMISSED = "dismissed"
  QUEUE_STATES = [ QUEUE_OPEN, QUEUE_SNOOZED, QUEUE_DONE, QUEUE_DISMISSED ].freeze

  validates :status, inclusion: { in: STATUSES }
  validates :queue_state, inclusion: { in: QUEUE_STATES }
  validates :destination, inclusion: { in: Carnelian::RoutingService::DESTINATIONS }, allow_nil: true

  scope :pending_approval, -> {
    where(status: STATUS_PENDING_APPROVAL)
      .joins(:email_message)
      .order(Arel.sql("email_messages.received_at DESC"), Arel.sql("email_messages.id DESC"))
  }
  scope :auto_labeled, -> {
    where(status: STATUS_AUTO_LABELED)
      .joins(:email_message)
      .order(Arel.sql("email_messages.received_at DESC"), Arel.sql("email_messages.id DESC"))
  }
  scope :reviewed, -> { where(status: [ STATUS_APPROVED, STATUS_REJECTED, STATUS_USER_CORRECTED ]).order(reviewed_at: :desc, id: :desc) }
  scope :p1, -> { where(urgency: "P1") }
  scope :threats, -> { where(category: "phishing_threat") }
  scope :deferred, -> {
    where(left_inbox: true).where(destination: Carnelian::RoutingService::DIGEST_DESTINATIONS)
  }
  # Inbox Focus: newest mail first (received_at), stable id tie-break.
  scope :actionable, -> {
    where(destination: "focus", action_required: true, queue_state: QUEUE_OPEN)
      .joins(:email_message)
      .order(Arel.sql("email_messages.received_at DESC"), Arel.sql("email_messages.id DESC"))
  }
  # Process queue: Suspect first, then newest received_at.
  scope :processing_queue, -> {
    where(queue_state: QUEUE_OPEN)
      .where("status = ? OR destination IN (?)", STATUS_PENDING_APPROVAL, %w[hold suspect])
      .where.not(category: %w[promotion spam])
      .joins(:email_message)
      .order(Arel.sql("CASE WHEN triage_records.destination = 'suspect' THEN 0 ELSE 1 END"),
        Arel.sql("email_messages.received_at DESC"), Arel.sql("email_messages.id DESC"))
  }
  scope :briefings, -> { where(category: "newsletter", destination: "briefing") }
  scope :receipts, -> { where(category: "receipt") }
  scope :shipping, -> { where(category: "shipping") }
  scope :applications, -> { where(category: "application") }
  scope :snoozed_due, -> {
    where(queue_state: QUEUE_SNOOZED).where(snoozed_until: ..Time.current)
  }

  def suggested_labels_data
    return [] if suggested_labels.blank?

    JSON.parse(suggested_labels) rescue []
  end

  def suggested_labels_data=(arr)
    self.suggested_labels = Array(arr).to_json
  end

  def applied_labels_data
    return [] if applied_labels.blank?

    JSON.parse(applied_labels) rescue []
  end

  def applied_labels_data=(arr)
    self.applied_labels = Array(arr).to_json
  end

  def risk_indicators_data
    return [] if risk_indicators.blank?

    JSON.parse(risk_indicators) rescue []
  end

  def risk_indicators_data=(arr)
    self.risk_indicators = Array(arr).to_json
  end

  def action_items_data
    return [] if action_items.blank?

    JSON.parse(action_items) rescue []
  end

  def action_items_data=(arr)
    self.action_items = Array(arr).to_json
  end

  def reasons_data
    return [] if reasons.blank?

    JSON.parse(reasons) rescue Array(reasons)
  end

  def reasons_data=(arr)
    self.reasons = Array(arr).to_json
  end

  def done!
    email_account.client.apply_labels(
      remote_id: email_message.remote_id,
      add_labels: [],
      remove_labels: [ "INBOX", "UNREAD" ]
    )
    email_message.update!(
      remote_labels_data: email_message.remote_labels_data - [ "INBOX", "UNREAD" ]
    )
    update!(queue_state: QUEUE_DONE, resolved_at: Time.current, snoozed_until: nil)
  end

  def snooze_until!(time)
    update!(queue_state: QUEUE_SNOOZED, snoozed_until: time, resolved_at: nil)
  end

  def reopen!
    update!(queue_state: QUEUE_OPEN, snoozed_until: nil, resolved_at: nil)
  end

  def dismiss!
    update!(queue_state: QUEUE_DISMISSED, resolved_at: Time.current, snoozed_until: nil)
  end

  def approve!(custom_labels: nil, train: false)
    router = Carnelian::RoutingService.new(email_account)
    labels = custom_labels.presence || suggested_labels_data
    destination = router.normalize_destination(
      self.destination.presence || router.destination_for(category: category, urgency: urgency, labels: labels)
    )
    leave_inbox = router.leave_inbox_for?(category: category, urgency: urgency, destination: destination)
    leave_inbox = true if Carnelian::RoutingService::DEFERRED.include?(destination)

    result = router.apply!(
      email_message,
      labels: labels.presence || router.labels_for_destination(destination),
      leave_inbox: leave_inbox,
      restore_inbox: should_restore_inbox?(destination)
    )
    train_sender!(destination) if train
    SenderStat.record_sighting!(email_account, email_message.sender, focus: destination == "focus")

    update!({
      status: STATUS_APPROVED,
      applied_labels_data: result[:add_labels],
      destination: destination,
      left_inbox: leave_inbox,
      reviewed_at: Time.current
    }.merge(queue_completion_attrs(destination: destination, action_required: action_required)))
  end

  def reject!(feedback: nil)
    update!(
      status: STATUS_REJECTED,
      user_feedback: feedback,
      reviewed_at: Time.current,
      queue_state: QUEUE_DISMISSED,
      resolved_at: Time.current,
      snoozed_until: nil
    )
  end

  def correct!(new_labels:, feedback: nil, train: false)
    router = Carnelian::RoutingService.new(email_account)
    labels = Array(new_labels)
    destination = router.destination_for(category: category, urgency: urgency, labels: labels)
    leave_inbox = Carnelian::RoutingService::DEFERRED.include?(destination) ||
                  router.leave_inbox_for?(category: category, urgency: urgency, destination: destination)

    result = router.apply!(
      email_message,
      labels: labels,
      leave_inbox: leave_inbox,
      restore_inbox: should_restore_inbox?(destination)
    )
    train_sender!(destination) if train
    SenderStat.record_sighting!(email_account, email_message.sender, focus: destination == "focus")

    update!({
      status: STATUS_USER_CORRECTED,
      applied_labels_data: result[:add_labels],
      destination: destination,
      left_inbox: leave_inbox,
      user_feedback: feedback,
      reviewed_at: Time.current
    }.merge(queue_completion_attrs(destination: destination, action_required: action_required)))
  end

  def route_to!(destination, train: true, feedback: nil, category: nil, action_required: nil)
    router = Carnelian::RoutingService.new(email_account)
    destination = router.normalize_destination(destination)
    raise ArgumentError, "invalid destination" unless Carnelian::RoutingService::DESTINATIONS.include?(destination)

    category = category.presence || self.category
    next_action_required = action_required.nil? ? self.action_required : action_required
    managed_labels = Carnelian::RoutingService::LABEL_FOR.values + Carnelian::RoutingService::SECONDARY_TAGS
    labels = router.labels_for_destination(
      destination,
      suggested: (suggested_labels_data - managed_labels) + secondary_labels_for(category)
    )
    leave_inbox = destination != "focus"
    restore_inbox = should_restore_inbox?(destination)

    result = router.apply!(
      email_message,
      labels: labels,
      leave_inbox: leave_inbox,
      restore_inbox: restore_inbox
    )
    train_sender!(destination) if train
    SenderStat.record_sighting!(email_account, email_message.sender, focus: destination == "focus")

    update!({
      status: STATUS_USER_CORRECTED,
      applied_labels_data: result[:add_labels],
      destination: destination,
      category: category,
      action_required: next_action_required,
      left_inbox: leave_inbox,
      user_feedback: feedback.presence || "Routed to #{destination}",
      reviewed_at: Time.current
    }.merge(queue_completion_attrs(destination: destination, action_required: next_action_required)))
  end

  private

  # Focus mail that still needs action stays open on Home; everything else leaves Process.
  def queue_completion_attrs(destination:, action_required:)
    if destination == "focus" && action_required
      { queue_state: QUEUE_OPEN, resolved_at: nil, snoozed_until: nil }
    else
      { queue_state: QUEUE_DONE, resolved_at: Time.current, snoozed_until: nil }
    end
  end

  def secondary_labels_for(category)
    {
      "receipt" => [ "Receipts" ],
      "shipping" => [ "Shipping" ],
      "application" => [ "Applications" ],
      "important" => [ "People" ],
      "actionable" => [ "People" ],
      "ops" => [ "Ops" ]
    }.fetch(category.to_s, [])
  end

  def should_restore_inbox?(destination)
    destination == "focus" && email_message.remote_labels_data.exclude?("INBOX")
  end

  def train_sender!(destination)
    SenderRule.upsert_for!(
      email_account,
      sender: email_message.sender,
      destination: destination,
      source: "correction"
    )
  end
end
