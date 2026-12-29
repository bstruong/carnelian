# frozen_string_literal: true

require "test_helper"

class TriageRecordsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Action Test", email: "action_test@example.com")
    @msg = EmailMessage.create!(email_account: @account, remote_id: "m-act-1", subject: "Action Subject")
    @record = TriageRecord.create!(
      email_account: @account,
      email_message: @msg,
      category: "billing",
      urgency: "P2",
      confidence: 0.80,
      action_required: true,
      suggested_labels_data: ["Finance/Invoices"],
      status: TriageRecord::STATUS_PENDING_APPROVAL
    )
  end

  test "approves record via HTML and Turbo Stream" do
    post approve_triage_record_path(@record)
    assert_redirected_to root_path(account_id: @account.id)
    assert_equal TriageRecord::STATUS_APPROVED, @record.reload.status

    # Turbo Stream request removes the card from the current view.
    post approve_triage_record_path(@record), as: :turbo_stream
    assert_response :success
    assert_match(/turbo-stream action="remove"/, response.body)
    assert_match(/triage_record_#{@record.id}/, response.body)
  end

  test "rejects record via HTML and Turbo Stream" do
    post reject_triage_record_path(@record, feedback: "Spam notice")
    assert_redirected_to root_path(account_id: @account.id)
    assert_equal TriageRecord::STATUS_REJECTED, @record.reload.status
    assert_equal "Spam notice", @record.user_feedback
  end

  test "corrects record with new custom labels" do
    post correct_triage_record_path(@record, labels: "Finance/Invoices, Action/P2-Pending", feedback: "Tax filing")
    assert_redirected_to root_path(account_id: @account.id)
    assert_equal TriageRecord::STATUS_USER_CORRECTED, @record.reload.status
    assert_empty @record.applied_labels_data
    assert_equal "Tax filing", @record.user_feedback
  end

  test "Developer Done stays queue-only and keeps INBOX" do
    @msg.update!(remote_labels_data: [ "INBOX", "UNREAD" ])
    post done_triage_record_path(@record)
    assert_includes @msg.reload.remote_labels_data, "INBOX"
    assert_includes @msg.remote_labels_data, "UNREAD"
    assert_equal TriageRecord::QUEUE_DONE, @record.reload.queue_state
  end

  test "routes record to hold and trains sender" do
    @msg.update!(sender: "hold-me@example.com", remote_labels_data: ["INBOX", "UNREAD"])

    post route_triage_record_path(@record), params: { destination: "hold", train: true }
    assert_redirected_to processing_queue_path

    @record.reload
    assert_equal TriageRecord::STATUS_USER_CORRECTED, @record.status
    assert_equal "hold", @record.destination
    assert_not @record.left_inbox
    assert_equal TriageRecord::QUEUE_DONE, @record.queue_state
    assert_includes @msg.reload.remote_labels_data, "INBOX"
    assert_equal "hold", SenderRule.find_by(pattern: "hold-me@example.com").destination
  end
end
