# frozen_string_literal: true

class DigestsController < ApplicationController
  before_action :set_digest, only: [ :show, :restore, :quarantine, :mark_read, :bulk ]

  def index
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    account_scope = @current_account ? [ @current_account ] : @accounts
    records = TriageRecord.where(email_account: account_scope)
      .joins(:email_message)
      .includes(:email_message, :email_account)
      .where.not(destination: %w[mute suspect])
      .where.not(category: %w[promotion spam])
      .where("email_messages.received_at >= ?", 7.days.ago)
      .order("email_messages.received_at DESC", "email_messages.id DESC")

    @sections = {
      actions: records.where(action_required: true, queue_state: [ TriageRecord::QUEUE_OPEN, TriageRecord::QUEUE_SNOOZED ]).limit(20),
      shipping: records.where(category: "shipping").limit(12),
      receipts: records.where(category: "receipt").limit(12),
      applications: records.where(category: "application").limit(12),
      briefings: records.where(category: "newsletter", destination: "briefing").limit(12)
    }
    @sections[:shipping] = @sections[:shipping].where.not(id: @sections[:actions].select(:id))
    @sections[:receipts] = @sections[:receipts].where.not(id: @sections[:actions].select(:id))
    @sections[:applications] = @sections[:applications].where.not(id: @sections[:actions].select(:id))
    @digests = DigestDelivery.recent.includes(:email_account).limit(10)
  end

  def show
    @messages = @digest.messages
  end

  def create
    account = EmailAccount.find(params[:email_account_id])
    @digest = Carnelian::DigestService.new(account).generate!
    redirect_to @digest ? digest_path(@digest) : today_path,
      notice: @digest ? "Briefing generated." : "Nothing new to brief."
  end

  def restore
    message = find_digest_message(params[:email_message_id])
    route_message!(message, "focus", train: ActiveModel::Type::Boolean.new.cast(params[:train]))
    respond_digest_action("Restored to Focus.")
  end

  def quarantine
    message = find_digest_message(params[:email_message_id])
    route_message!(message, "suspect", train: true)
    respond_digest_action("Moved to Suspect.")
  end

  # Label-only: no longer clears Gmail UNREAD. UI removal follows in the next slice.
  def mark_read
    respond_digest_action("Mark read disabled — Carnelian no longer clears UNREAD.")
  end

  def bulk
    ids = Array(params[:email_message_ids]).map(&:to_i)
    action = params[:bulk_action].to_s
    messages = @digest.messages.where(id: ids)

    messages.each do |message|
      case action
      when "restore"
        route_message!(message, "focus", train: false)
      when "quarantine"
        route_message!(message, "suspect", train: true)
      when "train_inbox"
        route_message!(message, "focus", train: true)
      when "mark_read"
        # no-op: Carnelian no longer clears UNREAD
      end
    end

    notice = action == "mark_read" ? "Mark read disabled — UNREAD left unchanged." : "Applied #{action.humanize} to #{messages.size} messages."
    redirect_to digest_path(@digest), notice: notice
  end

  private

  def set_digest
    @digest = DigestDelivery.find(params[:id])
  end

  def find_digest_message(id)
    message = EmailMessage.find(id)
    raise ActiveRecord::RecordNotFound unless @digest.item_ids_data.include?(message.id)

    message
  end

  def route_message!(message, destination, train:)
    record = message.triage_record
    if record
      record.route_to!(destination, train: train)
    else
      router = Carnelian::RoutingService.new(message.email_account)
      destination = router.normalize_destination(destination)
      labels = router.labels_for_destination(destination)
      router.apply!(message, labels: labels)
      SenderRule.upsert_for!(message.email_account, sender: message.sender, destination: destination, source: "correction") if train
    end
  end

  def respond_digest_action(notice)
    respond_to do |format|
      format.turbo_stream { render :action_result }
      format.html { redirect_to digest_path(@digest), notice: notice }
    end
  end
end
