# frozen_string_literal: true

require "test_helper"

class EvalClassifierTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Eval Classify", email: "eval-classify@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
  end

  test "predict returns labels confidence and model_id without writing Gmail" do
    message = EmailMessage.create!(
      email_account: @account, remote_id: "pred-1", sender: "billing@example.com",
      subject: "Invoice receipt", snippet: "Your payment receipt", remote_labels_data: [ "INBOX" ]
    )

    result = Carnelian::Eval::Classifier.predict(message)

    assert_equal [ "Receipts" ], result.labels
    assert_in_delta 0.92, result.confidence
    assert_equal "gemma4-12b", result.model_id
    assert_empty @account.client.applied_labels_log
  end

  test "predict drops labels that do not exist on the account" do
    @account.gmail_labels.where(name: "Receipts").delete_all
    message = EmailMessage.create!(
      email_account: @account, remote_id: "pred-2", sender: "billing@example.com",
      subject: "Invoice receipt", snippet: "Your payment receipt"
    )

    assert_empty Carnelian::Eval::Classifier.predict(message).labels
  end

  test "predict falls back to the deterministic ranker when the model is down" do
    message = EmailMessage.create!(
      email_account: @account, remote_id: "pred-3", sender: "news@example.com",
      subject: "Weekly digest", snippet: "Your job alert digest"
    )
    classifier = Carnelian::Eval::Classifier.new(message)
    classifier.define_singleton_method(:inference_client) { nil }

    result = classifier.predict

    assert_equal "deterministic", result.model_id
    assert_equal Carnelian::DeterministicRanker.new(message).rank.confidence, result.confidence
  end
end
