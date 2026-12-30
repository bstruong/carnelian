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
end
