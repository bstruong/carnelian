# frozen_string_literal: true

require "test_helper"

class AccuracyProgressTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Personal", email: "progress@example.com")
  end

  test "reports agreement from confirmed samples for one account" do
    sample_and_answer("p-1", [ "Digests" ], [ "Digests" ])
    sample_and_answer("p-2", [ "Receipts" ], [ "Digests" ])

    row = Carnelian::Eval::AccuracyProgress.new(@account).to_h

    assert_equal "Personal", row[:account]
    assert_equal 2, row[:reviewed]
    assert_in_delta 0.5, row[:agreement]
    assert_equal false, row[:ready]
  end

  test "does not mark hand-off ready before 200 emails and 2 weeks" do
    sample_and_answer("p-3", [ "Events" ], [ "Events" ])
    Correction.update_all(created_at: 15.days.ago)

    row = Carnelian::Eval::AccuracyProgress.new(@account).to_h

    assert_equal 1, row[:reviewed]
    assert_operator row[:days], :>=, 14
    assert_equal false, row[:ready]
  end

  def sample_and_answer(remote_id, predicted, gold)
    message = EmailMessage.create!(
      email_account: @account, remote_id: remote_id, sender: "sender@example.com",
      subject: "SYNTHETIC #{remote_id}", snippet: "Body omitted", received_at: Time.current
    )
    AccuracySample.create!(
      email_account: @account, email_message: message, predicted_labels_data: predicted,
      model_id: "gemma4-12b", stratum: predicted.first || "unlabeled", sampled_at: Time.current
    )
    Correction.create!(
      email_account: @account, email_message: message,
      from_labels_data: predicted, to_labels_data: gold,
      source: predicted == gold ? "review_confirm" : "review_override"
    )
  end
end
