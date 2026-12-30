# frozen_string_literal: true

require "test_helper"
require "rake"

class SafeRetriageRakeTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    Rails.application.load_tasks unless Rake::Task.task_defined?("email:safe_retriage_dry_run")
    @account = EmailAccount.create!(name: "Rake Retriage", email: "rake-retriage@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
    message = EmailMessage.create!(email_account: @account, remote_id: "rake-1", sender: "billing@example.com",
      subject: "Paid Receipt: Invoice #1", snippet: "Your payment receipt", received_at: Time.current,
      remote_labels_data: [ "INBOX" ])
    @account.client.add_fixture(remote_id: "rake-1", thread_id: "t-rake", sender: message.sender,
      subject: message.subject, snippet: message.snippet, body_plain: "", received_at: Time.current,
      raw_headers: {}, remote_labels: [ "INBOX" ])
    TriageRecord.create!(email_message: message, email_account: @account, status: TriageRecord::STATUS_AUTO_LABELED,
      classification_version: "v10", model_id: "deterministic", applied_labels_data: [ "Label_32" ],
      category: "receipt", urgency: "P3", queue_state: "open")
  end

  test "dry-run rake prints summary counts and writes nothing to Gmail" do
    out = capture_io { invoke_retriage("email:safe_retriage_dry_run", @account.id, 5) }.first
    assert_match(/Safe retriage dry-run account ##{@account.id}/, out)
    assert_match(/predicted: 1/, out)
    assert_empty @account.client.applied_labels_log
  end

  test "apply rake refuses without CONFIRM=retriage" do
    error = assert_raises(SystemExit) { invoke_retriage("email:safe_retriage_apply", @account.id, 5) }
    assert_match(/CONFIRM=retriage/, error.message)
    assert_empty @account.client.applied_labels_log
  end

  private

  def invoke_retriage(name, *args)
    task = Rake::Task[name]
    task.reenable
    task.invoke(*args.map(&:to_s))
  end
end
