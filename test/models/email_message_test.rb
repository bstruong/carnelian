# frozen_string_literal: true

require "test_helper"

class EmailMessageTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Test Account", email: "msg_test@example.com")
  end

  test "enforces remote_id uniqueness scoped to account" do
    EmailMessage.create!(email_account: @account, remote_id: "rem-101", subject: "First")
    dup = EmailMessage.new(email_account: @account, remote_id: "rem-101", subject: "Second")
    assert_not dup.valid?
    assert_includes dup.errors[:remote_id], "has already been taken"

    # Same remote_id on different account is allowed
    other_acc = EmailAccount.create!(name: "Other Account", email: "other@example.com")
    diff_acc_msg = EmailMessage.new(email_account: other_acc, remote_id: "rem-101", subject: "Second")
    assert diff_acc_msg.valid?
  end

  test "serializes headers and remote labels" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-102",
      subject: "Headers Test",
      raw_headers_data: { "Received-SPF" => "pass", "DKIM-Signature" => "valid" },
      remote_labels_data: ["INBOX", "UNREAD"]
    )

    msg.reload
    assert_equal "pass", msg.raw_headers_data["Received-SPF"]
    assert_equal ["INBOX", "UNREAD"], msg.remote_labels_data
  end

  test "unprocessed scope returns messages without triage records" do
    m1 = EmailMessage.create!(email_account: @account, remote_id: "rem-u1", subject: "U1")
    m2 = EmailMessage.create!(email_account: @account, remote_id: "rem-u2", subject: "U2")

    TriageRecord.create!(
      email_account: @account,
      email_message: m1,
      category: "general",
      urgency: "P3",
      confidence: 0.9,
      action_required: false,
      status: TriageRecord::STATUS_AUTO_LABELED
    )

    unprocessed = @account.email_messages.unprocessed
    assert_includes unprocessed, m2
    assert_not_includes unprocessed, m1
  end

  test "in_gmail_inbox includes exact INBOX token and ignores archived or blank labels" do
    inbox = EmailMessage.create!(
      email_account: @account, remote_id: "rem-inbox", subject: "In inbox",
      remote_labels_data: [ "INBOX", "UNREAD" ], received_at: 1.hour.ago
    )
    archived = EmailMessage.create!(
      email_account: @account, remote_id: "rem-archived", subject: "Archived",
      remote_labels_data: [ "UNREAD" ], received_at: 30.minutes.ago
    )
    blank = EmailMessage.create!(
      email_account: @account, remote_id: "rem-blank", subject: "Blank labels"
    )
    named = EmailMessage.create!(
      email_account: @account, remote_id: "rem-named", subject: "Named Inbox",
      remote_labels_data: [ "Inbox" ]
    )

    inbox_ids = EmailMessage.in_gmail_inbox.where(email_account: @account).pluck(:id)
    assert_equal [ inbox.id ], inbox_ids
    assert_not_includes inbox_ids, archived.id
    assert_not_includes inbox_ids, blank.id
    assert_not_includes inbox_ids, named.id
  end

  test "recent and account association default to newest received_at first" do
    older = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-old",
      subject: "Older",
      received_at: 2.days.ago
    )
    newer = EmailMessage.create!(
      email_account: @account,
      remote_id: "rem-new",
      subject: "Newer",
      received_at: 1.hour.ago
    )

    assert_equal [ newer, older ], EmailMessage.recent.where(email_account: @account).to_a
    assert_equal [ newer, older ], @account.email_messages.to_a
  end
end
