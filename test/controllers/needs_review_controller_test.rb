# frozen_string_literal: true

require "test_helper"

class NeedsReviewControllerTest < ActionDispatch::IntegrationTest
  setup do
    @account = EmailAccount.create!(name: "Review Test", email: "review_test@example.com")
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "rev-1", sender: "events@example.com",
      subject: "SYNTHETIC potluck", snippet: "Bring a dish", received_at: Time.current
    )
    @record = TriageRecord.create!(
      email_account: @account, email_message: @message,
      status: TriageRecord::STATUS_AUTO_LABELED, destination: "hold",
      queue_state: TriageRecord::QUEUE_OPEN, confidence: 0.62,
      confidence_band: TriageRecord::BAND_REVIEW, classifier_labels_data: [ "Events" ]
    )
  end

  test "lists low confidence mail with candidate labels and score" do
    get needs_review_path

    assert_response :success
    assert_select ".command-title", text: "Needs review"
    assert_select "h2", text: "SYNTHETIC potluck"
    assert_select ".label-pill", text: /Events/
    assert_select ".status-chip", text: "62%"
  end

  test "filters Needs review to one account" do
    other = EmailAccount.create!(name: "Other Review", email: "other_review@example.com")
    other_msg = EmailMessage.create!(email_account: other, remote_id: "rev-2", subject: "Other mail", received_at: Time.current)
    TriageRecord.create!(
      email_account: other, email_message: other_msg, status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold", queue_state: TriageRecord::QUEUE_OPEN, confidence: 0.4,
      confidence_band: TriageRecord::BAND_REVIEW, classifier_labels_data: [ "Digests" ]
    )

    get needs_review_path(account_id: @account.id)

    assert_response :success
    assert_select "h2", text: "SYNTHETIC potluck"
    assert_select "h2", text: "Other mail", count: 0
  end

  test "confirm applies the candidate existing label and drops the row from Needs review" do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::LabelInventorySync.new(@account).sync!
    @message.update!(remote_labels_data: [ "INBOX" ])
    @account.client.add_fixture(
      remote_id: @message.remote_id, thread_id: "t-rev-1", sender: @message.sender,
      subject: @message.subject, snippet: @message.snippet, body_plain: "", received_at: Time.current,
      raw_headers: {}, remote_labels: [ "INBOX" ]
    )

    post confirm_needs_review_path(@record)

    assert_redirected_to needs_review_path
    @record.reload
    assert_equal TriageRecord::BAND_HIGH, @record.confidence_band
    assert_includes @record.applied_labels_data, "Label_29"
    assert_includes @message.reload.remote_labels_data, "INBOX"
    assert_not_includes TriageRecord.needs_review, @record
  end

  test "pick other applies an existing label and drops the row from Needs review" do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::LabelInventorySync.new(@account).sync!
    @message.update!(remote_labels_data: [ "INBOX" ])
    @account.client.add_fixture(
      remote_id: @message.remote_id, thread_id: "t-rev-1", sender: @message.sender,
      subject: @message.subject, snippet: @message.snippet, body_plain: "", received_at: Time.current,
      raw_headers: {}, remote_labels: [ "INBOX" ]
    )

    post pick_label_needs_review_path(@record), params: { label: "Digests" }

    assert_redirected_to needs_review_path
    @record.reload
    assert_equal [ "Digests" ], @record.classifier_labels_data
    assert_includes @record.applied_labels_data, "Label_8"
    assert_includes @message.reload.remote_labels_data, "INBOX"
    assert_not_includes TriageRecord.needs_review, @record
  end

  test "pick other refuses a label that does not exist on the account" do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::LabelInventorySync.new(@account).sync!

    post pick_label_needs_review_path(@record), params: { label: "Brand New Label" }

    assert_redirected_to needs_review_path
    assert_equal TriageRecord::BAND_REVIEW, @record.reload.confidence_band
    assert_empty @account.client.applied_labels_log
  end

  test "leave unlabeled clears the review band without writing Gmail" do
    Carnelian::Gmail::Factory.reset_mock!

    post leave_unlabeled_needs_review_path(@record)

    assert_redirected_to needs_review_path
    assert_nil @record.reload.confidence_band
    assert_empty @account.client.applied_labels_log
    assert_not_includes TriageRecord.needs_review, @record
  end
end
