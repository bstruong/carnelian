# frozen_string_literal: true

require "test_helper"

class SafeRetriageServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Safe Retriage", email: "safe-retriage@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
    @message = inbox_message("retriage-1", "Paid Receipt: Invoice #1", "Your payment receipt")
    @record = seed_v10!(@message)
  end

  test "dry-run stores gemma predictions for v10 deterministic inbox rows without Gmail writes" do
    summary = Carnelian::SafeRetriageService.new(@account, limit: 10).dry_run!
    @record.reload
    assert_equal [ 1, 1, 0 ], [ summary.scanned, summary.predicted, summary.errors ]
    assert_equal "gemma4-12b", @record.model_id
    assert_includes @record.classifier_labels_data, "Receipts"
    assert_equal [ "v10", [ "Label_32" ], TriageRecord::STATUS_AUTO_LABELED ],
      [ @record.classification_version, @record.applied_labels_data, @record.status ]
    assert_empty @account.client.applied_labels_log
  end

  test "dry-run skips user-corrected records and leaves their labels untouched" do
    @record.update!(status: TriageRecord::STATUS_USER_CORRECTED)
    summary = Carnelian::SafeRetriageService.new(@account).dry_run!
    assert_equal [ 0, 1 ], [ summary.scanned, summary.skipped ]
    assert_equal "deterministic", @record.reload.model_id
    assert_empty @account.client.applied_labels_log
  end

  test "dry-run defaults to INBOX and honors limit plus date range" do
    archived = seed_v10!(inbox_message("retriage-archived", "Paid Receipt: Invoice #2", "receipt", labels: [ "UNREAD" ]), 2.days.ago)
    old = seed_v10!(inbox_message("retriage-old", "Paid Receipt: Invoice #3", "receipt"), 10.days.ago)
    ranged = Carnelian::SafeRetriageService.new(@account, limit: 1, start_on: Date.current - 3, end_on: Date.current).dry_run!
    assert_equal 1, ranged.scanned
    assert_equal "deterministic", archived.reload.model_id
    assert_equal "deterministic", old.reload.model_id
    assert_equal 3, Carnelian::SafeRetriageService.new(@account, limit: 10, inbox_only: false).dry_run!.scanned
  end

  test "dry-run records a retryable error when classify falls back instead of storing ranker output" do
    original = Carnelian::Eval::Classifier.method(:predict)
    Carnelian::Eval::Classifier.define_singleton_method(:predict) do |_msg|
      Carnelian::Eval::Classifier::Result.new(labels: [ "Receipts" ], confidence: 0.99, model_id: "deterministic")
    end
    summary = Carnelian::SafeRetriageService.new(@account).dry_run!
    assert_equal [ 1, 0 ], [ summary.errors, summary.predicted ]
    assert_equal "deterministic", @record.reload.model_id
    assert_nil @record.classified_at
  ensure
    Carnelian::Eval::Classifier.define_singleton_method(:predict, original)
  end

  private

  def inbox_message(remote_id, subject, snippet, labels: [ "INBOX", "UNREAD" ])
    message = EmailMessage.create!(email_account: @account, remote_id: remote_id, sender: "billing@example.com",
      subject: subject, snippet: snippet, received_at: Time.current, remote_labels_data: labels)
    @account.client.add_fixture(remote_id: remote_id, thread_id: "t-#{remote_id}", sender: message.sender,
      subject: subject, snippet: snippet, body_plain: "", received_at: message.received_at, raw_headers: {}, remote_labels: labels)
    message
  end

  def seed_v10!(message, received_at = Time.current)
    message.update!(received_at: received_at)
    TriageRecord.create!(email_message: message, email_account: @account, status: TriageRecord::STATUS_AUTO_LABELED,
      classification_version: "v10", model_id: "deterministic", classify_pending: false,
      applied_labels_data: [ "Label_32" ], category: "receipt", urgency: "P3", queue_state: "open")
  end
end
