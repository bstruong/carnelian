# frozen_string_literal: true

require "test_helper"

class EmailAccountsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Sync Ctrl Test", email: "sync_ctrl@example.com")
  end

  test "renders accounts index" do
    get email_accounts_path
    assert_response :success
    assert_select ".page-title", text: "Accounts"
    assert_select ".account-card-name", text: "Sync Ctrl Test"
  end

  test "enqueues per-account sync job instead of syncing in the request" do
    assert_enqueued_with(job: SyncAndTriageAccountJob, args: [ @account.id ]) do
      post sync_email_account_path(@account)
    end

    assert_redirected_to email_accounts_path
    follow_redirect!
    assert_response :success
    assert_match(/Sync queued for Sync Ctrl Test/, response.body)
    assert_match(/GPU runs only for new or reclassified mail/, response.body)
    assert_equal EmailAccount::SYNC_STATUS_QUEUED, @account.reload.last_sync_status
    assert_equal 0, @account.email_messages.count
  end

  test "enqueues batch sync job for sync_all" do
    second_account = EmailAccount.create!(name: "Second Account", email: "second@example.com")

    assert_enqueued_with(job: BatchSyncAndTriageJob) do
      post sync_all_email_accounts_path
    end

    assert_redirected_to email_accounts_path
    follow_redirect!
    assert_response :success
    assert_match(/Sync queued for 2 accounts/, response.body)
    assert_equal EmailAccount::SYNC_STATUS_QUEUED, @account.reload.last_sync_status
    assert_equal EmailAccount::SYNC_STATUS_QUEUED, second_account.reload.last_sync_status
  end

  test "sync_all turbo stream prepends a visible flash toast" do
    assert_enqueued_with(job: BatchSyncAndTriageJob) do
      post sync_all_email_accounts_path, as: :turbo_stream
    end

    assert_response :success
    assert_equal Mime[:turbo_stream].to_s, response.media_type
    assert_match(/turbo-stream.*action="prepend".*target="flash"/m, response.body)
    assert_match(/Sync queued for 1 account/, response.body)
    assert_match(/GPU runs only for new or reclassified mail/, response.body)
  end

  test "updates taxonomy via YAML upload or form edit" do
    new_yaml = {
      "labels" => [
        { "name" => "Custom/Urgent", "description" => "Custom emergency label" }
      ],
      "routing_rules" => ["Always label emergencies as Custom/Urgent"]
    }.to_yaml

    patch email_account_path(@account), params: { taxonomy_yaml: new_yaml }
    assert_redirected_to email_account_path(@account)

    @account.reload
    assert_equal ["Custom/Urgent"], @account.allowed_labels
  end

  test "updates automation settings from form toggles" do
    patch email_account_path(@account), params: {
      settings: {
        auto_quarantine_phishing: "1",
        notify_on_p1: "0",
        notify_on_uncertain: "1",
        digest_enabled: "1",
        digest_hour: "9",
        llm_enrichment_enabled: "1",
        model_preset: "gemma4-4b",
        deep_audit_model_preset: "gemma4-27b"
      }
    }

    assert_redirected_to email_account_path(@account)
    settings = @account.reload.settings_data
    assert_nil settings["auto_archive_p4"]
    assert_equal true, settings["auto_quarantine_phishing"]
    assert_equal false, settings["notify_on_p1"]
    assert_equal 9, settings["digest_hour"]
    assert_equal true, settings["llm_enrichment_enabled"]
  end

  test "account settings page omits auto-archive toggle" do
    get email_account_path(@account)
    assert_response :success
    assert_no_match(/settings\[auto_archive_p4\]/, response.body)
    assert_no_match(/Auto-defer Hold/, response.body)
  end

  test "index shows last sync error when present" do
    @account.update!(
      last_sync_status: EmailAccount::SYNC_STATUS_ERROR,
      last_sync_error: "Net::OpenTimeout: execution expired"
    )

    get email_accounts_path
    assert_response :success
    assert_select ".status-sync-error", text: /Error/
    assert_match(/Net::OpenTimeout/, response.body)
  end

  test "index renders range backfill form" do
    get email_accounts_path
    assert_response :success
    assert_select ".backfill-panel"
    assert_select "form.backfill-form"
    assert_select "input[name=start_on]"
    assert_select "input[name=end_on]"
  end

  test "enqueues date-range backfill jobs" do
    assert_enqueued_with(job: GmailBackfillJob) do
      post backfill_email_accounts_path, params: {
        email_account_id: @account.id,
        start_on: "2026-09-01",
        end_on: "2026-09-15"
      }
    end

    assert_redirected_to email_accounts_path
    follow_redirect!
    assert_match(/Backfill queued/, response.body)
    backfill = @account.gmail_backfills.last
    assert_equal Date.new(2026, 9, 1), backfill.start_on
    assert_equal Date.new(2026, 9, 15), backfill.end_on
    assert_equal GmailBackfill::STATUS_QUEUED, backfill.status
  end

  test "rejects backfill without start date" do
    assert_no_enqueued_jobs only: GmailBackfillJob do
      post backfill_email_accounts_path, params: { email_account_id: @account.id, start_on: "" }
    end
    assert_redirected_to email_accounts_path
    follow_redirect!
    assert_match(/Start date is required/, response.body)
  end

  test "rejects concurrent backfill for the same account" do
    GmailBackfill.create!(
      email_account: @account,
      start_on: Date.new(2026, 8, 1),
      status: GmailBackfill::STATUS_RUNNING
    )

    assert_no_enqueued_jobs only: GmailBackfillJob do
      post backfill_email_accounts_path, params: {
        email_account_id: @account.id,
        start_on: "2026-09-01"
      }
    end
    assert_redirected_to email_accounts_path
    follow_redirect!
    assert_match(/already running/i, response.body)
  end
end
