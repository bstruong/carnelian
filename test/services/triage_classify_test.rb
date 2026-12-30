# frozen_string_literal: true

require "test_helper"

class TriageClassifyTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Triage Classify", email: "triage-classify@example.com")
    Carnelian::SyncService.new(@account).sync!(limit: 10)
  end

  test "high confidence classify applies an existing label and stores the score" do
    msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")
    record = Carnelian::TriageService.new(msg).triage!

    assert_equal "gemma4-12b", record.model_id
    assert_equal TriageRecord::BAND_HIGH, record.confidence_band
    assert_includes record.classifier_labels_data, "Receipts"
    assert_includes record.applied_labels_data, "Label_32"
    assert_not record.classify_pending
    assert_includes msg.reload.remote_labels_data, "INBOX"
  end

  test "low confidence mail goes to Needs review without a guessed label" do
    msg = EmailMessage.create!(
      email_account: @account, remote_id: "low-conf-1", sender: "pat@example.com",
      subject: "Quick question", snippet: "Are you free Thursday?",
      remote_labels_data: [ "INBOX" ]
    )
    @account.client.add_fixture(
      remote_id: msg.remote_id, thread_id: "t-low", sender: msg.sender, subject: msg.subject,
      snippet: msg.snippet, body_plain: "", received_at: Time.current, raw_headers: {},
      remote_labels: [ "INBOX" ]
    )

    record = Carnelian::TriageService.new(msg).triage!

    assert_equal TriageRecord::BAND_REVIEW, record.confidence_band
    assert_empty record.applied_labels_data
    assert_includes TriageRecord.needs_review, record
    assert_includes msg.reload.remote_labels_data, "INBOX"
  end

  test "model down keeps mail in Inbox marked pending and still uses the ranker" do
    msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")
    original_available = Carnelian::Eval::Classifier.method(:model_available?)
    original_predict = Carnelian::Eval::Classifier.method(:predict)
    Carnelian::Eval::Classifier.define_singleton_method(:model_available?) { false }
    Carnelian::Eval::Classifier.define_singleton_method(:predict) do |email_message|
      decision = Carnelian::DeterministicRanker.new(email_message).rank
      Carnelian::Eval::Classifier::Result.new(labels: [], confidence: decision.confidence, model_id: "deterministic")
    end

    record = Carnelian::TriageService.new(msg).triage!

    assert record.classify_pending
    assert_equal "deterministic", record.model_id
    assert_nil record.confidence_band
    assert_includes msg.reload.remote_labels_data, "INBOX"
    assert Carnelian::TriageService.needs_triage?(msg.reload)
  ensure
    Carnelian::Eval::Classifier.define_singleton_method(:model_available?, original_available)
    Carnelian::Eval::Classifier.define_singleton_method(:predict, original_predict)
  end
end
