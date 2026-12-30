# frozen_string_literal: true

require "test_helper"

class SyncAndTriageAccountJobTest < ActiveJob::TestCase
  class TimeoutClient
    def initialize(_account = nil); end
    def fetch_messages(**); raise Net::OpenTimeout, "execution expired"; end
    def fetch_history(**); raise Net::OpenTimeout, "execution expired"; end
    def current_history_id; "1"; end
    def apply_labels(*); []; end
    def list_labels; []; end
    def reset!; end
  end

  class InvalidGrantClient
    def initialize(_account = nil); end
    def fetch_messages(**); raise Signet::AuthorizationError, "invalid_grant: Token has been expired or revoked."; end
    def fetch_history(**); raise Signet::AuthorizationError, "invalid_grant: Token has been expired or revoked."; end
    def current_history_id; "1"; end
    def apply_labels(*); []; end
    def list_labels; []; end
    def reset!; end
  end

  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    Carnelian::Notifications::NtfyService.sent_notifications = []
    Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings = []
    ENV["NTFY_URL"] = "http://ntfy.test/watchtower-alerts"
    ENV["UPTIME_KUMA_PUSH_URL_SYNC"] = "http://kuma.test/api/push/sync"
    @account = EmailAccount.create!(name: "Job Test", email: "job_test@example.com")
  end

  teardown do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    ENV.delete("NTFY_URL")
    ENV.delete("UPTIME_KUMA_PUSH_URL_SYNC")
    Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings = []
  end


  test "performs sync and triage for one account" do
    assert_difference -> { @account.email_messages.count }, 5 do
      assert_difference -> { @account.triage_records.count }, 5 do
        SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)
      end
    end

    @account.reload
    assert_equal EmailAccount::SYNC_STATUS_OK, @account.last_sync_status
    assert_nil @account.last_sync_error
    assert_not_nil @account.last_synced_at
    assert_equal 1, Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings.size
  end

  test "account sync enqueues classify backfill after History sync" do
    assert_enqueued_with(job: ClassifyBackfillJob) do
      SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)
    end
  end

  test "records transport failures after retries and alerts once per streak" do
    Carnelian::Gmail::Factory.mock_client_instance = TimeoutClient.new(@account)

    # retry_on with a block records the failure and does not re-raise after attempts.
    assert_nothing_raised do
      perform_enqueued_jobs only: SyncAndTriageAccountJob do
        SyncAndTriageAccountJob.perform_later(@account.id, limit: 10)
      end
    end

    @account.reload
    assert_equal EmailAccount::SYNC_STATUS_ERROR, @account.last_sync_status
    assert_match(/execution expired/, @account.last_sync_error)
    assert_not_nil @account.sync_failure_notified_at
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size

    first_notified_at = @account.sync_failure_notified_at
    perform_enqueued_jobs only: SyncAndTriageAccountJob do
      SyncAndTriageAccountJob.perform_later(@account.id, limit: 10)
    end
    assert_equal first_notified_at, @account.reload.sync_failure_notified_at
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
  end

  test "clears sync failure alert stamp after a successful sync" do
    @account.update!(
      last_sync_status: EmailAccount::SYNC_STATUS_ERROR,
      last_sync_error: "previous boom",
      sync_failure_notified_at: 1.hour.ago
    )

    SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)

    @account.reload
    assert_equal EmailAccount::SYNC_STATUS_OK, @account.last_sync_status
    assert_nil @account.sync_failure_notified_at
  end

  test "records invalid_grant without retrying forever" do
    Carnelian::Gmail::Factory.mock_client_instance = InvalidGrantClient.new(@account)

    assert_nothing_raised do
      SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)
    end

    @account.reload
    assert_equal EmailAccount::SYNC_STATUS_ERROR, @account.last_sync_status
    assert_match(/authorization failed/i, @account.last_sync_error)
    assert_match(/Reconnect/, @account.last_sync_error)
  end

  test "skips inactive accounts" do
    @account.update!(active: false)

    assert_no_difference -> { EmailMessage.count } do
      SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)
    end
  end

  test "sync before mappings does not retriage v9 records or drop applied labels" do
    SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)
    record = seed_stale_applied_record!

    SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)

    record.reload
    assert_equal "v9", record.classification_version
    assert_equal [ "Label_3" ], record.applied_labels_data
  end

  test "mapped account retriages stale records on the next sync" do
    SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)
    record = seed_stale_applied_record!
    @account.category_label_mappings.find_by!(internal_category: "applications").update!(gmail_label_id: "Label_3")

    SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)

    assert_equal Carnelian::TriageService::CLASSIFICATION_VERSION, record.reload.classification_version
  end

  test "operator opt-in retriages stale records before mappings exist" do
    SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)
    record = seed_stale_applied_record!
    @account.update!(settings: @account.settings_data.merge("allow_unmapped_classification_retriage" => true).to_json)

    SyncAndTriageAccountJob.perform_now(@account.id, limit: 10)

    assert_equal Carnelian::TriageService::CLASSIFICATION_VERSION, record.reload.classification_version
  end

  private

  def seed_stale_applied_record!
    record = @account.triage_records.first
    record.update!(classification_version: "v9", applied_labels_data: [ "Label_3" ])
    record
  end
end
