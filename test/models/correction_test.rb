# frozen_string_literal: true

require "test_helper"

class CorrectionTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Answer Key", email: "answer-key@example.com")
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "corr-1", sender: "news@example.com",
      subject: "SYNTHETIC digest", snippet: "Weekly list", received_at: Time.current
    )
  end

  test "stores confirm and override answers without message bodies" do
    correction = Correction.create!(
      email_account: @account, email_message: @message,
      from_labels_data: [ "Digests" ], to_labels_data: [ "Digests" ],
      source: "review_confirm"
    )

    assert_equal [ "Digests" ], correction.to_labels_data
    assert_equal "review_confirm", correction.source
    refute_includes correction.attributes.keys, "body"
  end

  test "is deletable so the message can be reviewed again" do
    correction = Correction.create!(
      email_account: @account, email_message: @message,
      from_labels_data: [ "Receipts" ], to_labels_data: [ "Digests" ],
      source: "review_override"
    )

    assert_difference("Correction.count", -1) { correction.destroy! }
  end

  test "rejects an unknown source" do
    correction = Correction.new(
      email_account: @account, email_message: @message,
      from_labels_data: [], to_labels_data: [ "Events" ], source: "gmail_ui"
    )

    assert_not correction.valid?
    assert_includes correction.errors[:source], "is not included in the list"
  end
end
