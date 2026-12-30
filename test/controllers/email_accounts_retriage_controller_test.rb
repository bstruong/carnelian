# frozen_string_literal: true

require "test_helper"

class EmailAccountsRetriageControllerTest < ActionDispatch::IntegrationTest
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Retriage UI", email: "retriage-ui@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
    message = EmailMessage.create!(email_account: @account, remote_id: "ui-1", sender: "billing@example.com",
      subject: "Paid Receipt: Invoice #1", snippet: "Your payment receipt", received_at: Time.current,
      remote_labels_data: [ "INBOX" ])
    @account.client.add_fixture(remote_id: "ui-1", thread_id: "t-ui", sender: message.sender,
      subject: message.subject, snippet: message.snippet, body_plain: "", received_at: Time.current,
      raw_headers: {}, remote_labels: [ "INBOX" ])
    TriageRecord.create!(email_message: message, email_account: @account, status: TriageRecord::STATUS_AUTO_LABELED,
      classification_version: "v10", model_id: "deterministic", applied_labels_data: [ "Label_32" ],
      category: "receipt", urgency: "P3", queue_state: "open")
  end

  test "account settings page shows dry-run and apply retriage controls" do
    get email_account_path(@account)
    assert_response :success
    assert_select "form[action=?]", retriage_dry_run_email_account_path(@account)
    assert_select "form[action=?]", retriage_apply_email_account_path(@account)
  end

  test "dry-run retriage button stores predictions without Gmail writes" do
    post retriage_dry_run_email_account_path(@account)
    assert_redirected_to email_account_path(@account)
    follow_redirect!
    assert_match(/Dry-run retriage scanned=1 predicted=1/, response.body)
    assert_equal "gemma4-12b", @account.triage_records.first.model_id
    assert_empty @account.client.applied_labels_log
  end

  test "apply retriage button refuses without confirm and writes nothing" do
    post retriage_apply_email_account_path(@account)
    assert_redirected_to email_account_path(@account)
    follow_redirect!
    assert_match(/confirm=retriage/, response.body)
    assert_empty @account.client.applied_labels_log
  end
end
