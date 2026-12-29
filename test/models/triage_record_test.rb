# frozen_string_literal: true

require "test_helper"

class TriageRecordTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Triage Test", email: "triage_test@example.com")
    @message = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-tr-1",
      subject: "Test Pending Item",
      remote_labels_data: [ "INBOX", "UNREAD" ]
    )
    @record = TriageRecord.create!(
      email_account: @account,
      email_message: @message,
      category: "production_alert",
      urgency: "P1",
      confidence: 0.95,
      action_required: true,
      suggested_labels_data: [ "Focus", "Ops" ],
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "focus"
    )
  end

  test "approving record updates status and applies labels via client" do
    @record.approve!

    assert_equal TriageRecord::STATUS_APPROVED, @record.status
    assert_empty @record.applied_labels_data
    assert_not_nil @record.reviewed_at
    assert_equal "focus", @record.destination
    assert_not @record.left_inbox

    log = @account.client.applied_labels_log
    assert_empty log
  end

  test "rejecting record updates status and records feedback" do
    @record.reject!(feedback: "False positive alert")

    assert_equal TriageRecord::STATUS_REJECTED, @record.status
    assert_equal "False positive alert", @record.user_feedback
    assert_not_nil @record.reviewed_at
  end

  test "correcting record applies custom labels and records feedback" do
    @record.correct!(new_labels: [ "Digests" ], feedback: "Moved to Digests")

    assert_equal TriageRecord::STATUS_USER_CORRECTED, @record.status
    assert_empty @record.applied_labels_data
    assert_equal "Moved to Digests", @record.user_feedback
  end

  test "route_to defers mail to Hold and trains sender" do
    @message.update!(sender: "promo@example.com", remote_labels_data: [ "INBOX", "UNREAD" ])

    @record.route_to!("hold", train: true)

    assert_equal TriageRecord::STATUS_USER_CORRECTED, @record.status
    assert_equal "hold", @record.destination
    assert_not @record.left_inbox
    assert_empty @record.applied_labels_data
    assert_includes @message.reload.remote_labels_data, "INBOX"
    assert_equal TriageRecord::QUEUE_DONE, @record.queue_state
    assert_not_nil @record.resolved_at

    rule = SenderRule.find_by(email_account: @account, pattern: "promo@example.com")
    assert_not_nil rule
    assert_equal "hold", rule.destination
  end

  test "route_to Focus with action keeps queue open" do
    @record.update!(queue_state: TriageRecord::QUEUE_OPEN, destination: "hold", action_required: false)

    @record.route_to!("focus", category: "important", action_required: true, train: false)

    assert_equal "focus", @record.destination
    assert_equal TriageRecord::QUEUE_OPEN, @record.queue_state
    assert_nil @record.resolved_at
  end

  test "reject dismisses from the processing queue" do
    @record.update!(queue_state: TriageRecord::QUEUE_OPEN)
    @record.reject!(feedback: "Noise")

    assert_equal TriageRecord::QUEUE_DISMISSED, @record.queue_state
    assert_not_nil @record.resolved_at
  end

  test "queue lifecycle snoozes, reopens, and completes actionable mail" do
    @record.snooze_until!(2.days.from_now)
    assert_equal TriageRecord::QUEUE_SNOOZED, @record.queue_state
    assert_not_nil @record.snoozed_until

    @record.reopen!
    assert_equal TriageRecord::QUEUE_OPEN, @record.queue_state

    @record.done!
    assert_equal TriageRecord::QUEUE_DONE, @record.queue_state
    assert_not_nil @record.resolved_at
    assert_includes @message.reload.remote_labels_data, "INBOX"
    assert_includes @message.remote_labels_data, "UNREAD"
  end

  test "Personal done archives INBOX and keeps UNREAD" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-done@example.com")
    message = EmailMessage.create!(
      email_account: personal, remote_id: "rem-personal-done", subject: "Archive me",
      remote_labels_data: [ "INBOX", "UNREAD" ]
    )
    record = TriageRecord.create!(
      email_account: personal, email_message: message, category: nil, urgency: "P3",
      confidence: 0.8, status: TriageRecord::STATUS_AUTO_LABELED, queue_state: TriageRecord::QUEUE_DONE
    )

    record.done!

    labels = message.reload.remote_labels_data
    refute_includes labels, "INBOX"
    assert_includes labels, "UNREAD"
    assert record.reload.left_inbox
    log = personal.client.applied_labels_log.last
    assert_equal [ "INBOX" ], log[:remove_labels]
    assert_empty log[:add_labels]
  end

  test "gmail_inbox lists INBOX mail newest first regardless of category or queue state" do
    @message.update!(received_at: 3.days.ago, remote_labels_data: [ "INBOX", "UNREAD" ])
    @record.update!(
      category: nil,
      action_required: false,
      status: TriageRecord::STATUS_AUTO_LABELED,
      queue_state: TriageRecord::QUEUE_DONE
    )

    newer_msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-inbox-new",
      subject: "Newer inbox",
      received_at: 1.hour.ago,
      remote_labels_data: [ "INBOX" ]
    )
    newer = TriageRecord.create!(
      email_account: @account,
      email_message: newer_msg,
      category: "Digests",
      urgency: "P4",
      confidence: 0.9,
      status: TriageRecord::STATUS_AUTO_LABELED,
      queue_state: TriageRecord::QUEUE_DONE
    )

    archived_msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-inbox-archived",
      subject: "Archived",
      received_at: 10.minutes.ago,
      remote_labels_data: [ "UNREAD" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: archived_msg,
      category: "Security",
      urgency: "P1",
      confidence: 0.9,
      action_required: true,
      status: TriageRecord::STATUS_AUTO_LABELED,
      queue_state: TriageRecord::QUEUE_OPEN
    )

    assert_equal [ newer.id, @record.id ], @account.triage_records.gmail_inbox.pluck(:id)
  end

  test "actionable and processing_queue order newest received_at first" do
    @message.update!(received_at: 3.days.ago)
    @record.update!(
      status: TriageRecord::STATUS_AUTO_LABELED,
      category: "Security",
      destination: "suspect",
      action_required: true,
      queue_state: TriageRecord::QUEUE_OPEN,
      rank_score: 10
    )

    newer_msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-tr-new",
      subject: "Newer Focus",
      received_at: 1.hour.ago
    )
    newer = TriageRecord.create!(
      email_account: @account,
      email_message: newer_msg,
      category: "Interviews",
      urgency: "P2",
      confidence: 0.9,
      action_required: true,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "focus",
      queue_state: TriageRecord::QUEUE_OPEN,
      rank_score: 1
    )

    assert_equal [ newer.id, @record.id ], TriageRecord.actionable.pluck(:id)

    hold_old = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-hold-old",
      subject: "Old Hold",
      received_at: 2.days.ago
    )
    hold_new = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-hold-new",
      subject: "New Hold",
      received_at: 30.minutes.ago
    )
    old_hold = TriageRecord.create!(
      email_account: @account,
      email_message: hold_old,
      category: "reference",
      urgency: "P3",
      confidence: 0.5,
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "hold",
      queue_state: TriageRecord::QUEUE_OPEN
    )
    new_hold = TriageRecord.create!(
      email_account: @account,
      email_message: hold_new,
      category: "reference",
      urgency: "P3",
      confidence: 0.5,
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "hold",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    # Suspect/Security stays ahead of hold mail; hold rows order by received_at.
    assert_equal [ @record.id, new_hold.id, old_hold.id ], TriageRecord.processing_queue.pluck(:id)
  end

  test "processing_queue keeps Suspect ahead of newer non-suspect mail" do
    @record.update!(status: TriageRecord::STATUS_AUTO_LABELED, destination: "mute", queue_state: TriageRecord::QUEUE_DONE)

    suspect_msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-suspect-old",
      subject: "Old Suspect",
      received_at: 4.days.ago
    )
    hold_msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-hold-fresh",
      subject: "Fresh Hold",
      received_at: 10.minutes.ago
    )
    suspect = TriageRecord.create!(
      email_account: @account,
      email_message: suspect_msg,
      category: "phishing_threat",
      urgency: "P1",
      confidence: 0.8,
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "suspect",
      queue_state: TriageRecord::QUEUE_OPEN
    )
    hold = TriageRecord.create!(
      email_account: @account,
      email_message: hold_msg,
      category: "reference",
      urgency: "P3",
      confidence: 0.5,
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "hold",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    assert_equal [ suspect.id, hold.id ], TriageRecord.processing_queue.pluck(:id)
  end
end
