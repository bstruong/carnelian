# frozen_string_literal: true

require "test_helper"

class AccuracySampleTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Sample Inbox", email: "sample-inbox@example.com")
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "samp-1", sender: "billing@example.com",
      subject: "SYNTHETIC receipt", snippet: "Paid", received_at: Time.current
    )
  end

  test "stores a dry-run prediction for one sampled message" do
    sample = AccuracySample.create!(
      email_account: @account, email_message: @message,
      predicted_labels_data: [ "Receipts" ], confidence: 0.92,
      model_id: "gemma4-12b", stratum: "receipts", sampled_at: Time.current
    )

    assert_equal [ "Receipts" ], sample.predicted_labels_data
    assert_equal "gemma4-12b", sample.model_id
  end

  test "pending review excludes messages that already have a correction" do
    sample = AccuracySample.create!(
      email_account: @account, email_message: @message,
      predicted_labels_data: [ "Receipts" ], sampled_at: Time.current
    )
    Correction.create!(
      email_account: @account, email_message: @message,
      from_labels_data: [ "Receipts" ], to_labels_data: [ "Receipts" ],
      source: "review_confirm"
    )

    assert_not_includes AccuracySample.pending_review, sample
    assert_includes AccuracySample.reviewed, sample
  end

  test "rejects a second sample of the same message" do
    AccuracySample.create!(email_account: @account, email_message: @message, sampled_at: Time.current)
    dup = AccuracySample.new(email_account: @account, email_message: @message, sampled_at: Time.current)

    assert_not dup.valid?
    assert_includes dup.errors[:email_message_id], "has already been taken"
  end
end
