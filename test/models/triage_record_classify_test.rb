# frozen_string_literal: true

require "test_helper"

class TriageRecordClassifyTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Classify", email: "classify@example.com")
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "cls-1", sender: "a@example.com",
      subject: "Hello", received_at: Time.current
    )
    @record = TriageRecord.create!(
      email_account: @account, email_message: @message,
      status: TriageRecord::STATUS_AUTO_LABELED, destination: "hold",
      queue_state: TriageRecord::QUEUE_OPEN
    )
  end

  test "stores classifier labels as json and lists needs review rows" do
    @record.update!(
      classifier_labels_data: [ "Events" ],
      confidence: 0.62,
      confidence_band: TriageRecord::BAND_REVIEW,
      classified_at: Time.current,
      model_id: "gemma4-12b"
    )

    assert_equal [ "Events" ], @record.reload.classifier_labels_data
    assert_includes TriageRecord.needs_review, @record
    assert_not @record.classify_pending
  end

  test "classify_pending scope finds mail waiting on the local model" do
    @record.update!(classify_pending: true)

    assert_includes TriageRecord.classify_pending, @record
  end

  test "rejects an unknown confidence band" do
    @record.confidence_band = "maybe"

    assert_not @record.valid?
  end
end
