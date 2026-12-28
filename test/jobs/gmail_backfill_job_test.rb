# frozen_string_literal: true

require "test_helper"

class GmailBackfillJobTest < ActiveJob::TestCase
  class TimeoutClient
    def initialize(_account = nil); end
    def fetch_messages(**); raise Net::OpenTimeout, "execution expired"; end
    def fetch_messages_page(**); raise Net::OpenTimeout, "execution expired"; end
    def fetch_history(**); raise Net::OpenTimeout, "execution expired"; end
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
    @account = EmailAccount.create!(name: "Backfill Job", email: "backfill_job@example.com")
  end

  teardown do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    ENV.delete("NTFY_URL")
    ENV.delete("UPTIME_KUMA_PUSH_URL_SYNC")
    Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings = []
  end

  test "completes a backfill and clears failure stamp" do
    backfill = GmailBackfill.create!(
      email_account: @account,
      start_on: 30.days.ago.to_date,
      status: GmailBackfill::STATUS_QUEUED,
      failure_notified_at: 1.hour.ago
    )

    assert_difference -> { @account.email_messages.count }, 5 do
      GmailBackfillJob.perform_now(backfill.id)
    end

    backfill.reload
    assert_equal GmailBackfill::STATUS_COMPLETED, backfill.status
    assert_nil backfill.failure_notified_at
    assert_operator backfill.fetched_count, :>=, 5
    assert_equal 1, Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings.size
  end

  test "records transport failures after retries and alerts once" do
    Carnelian::Gmail::Factory.mock_client_instance = TimeoutClient.new(@account)
    backfill = GmailBackfill.create!(
      email_account: @account,
      start_on: 30.days.ago.to_date,
      status: GmailBackfill::STATUS_QUEUED
    )

    assert_nothing_raised do
      perform_enqueued_jobs only: GmailBackfillJob do
        GmailBackfillJob.perform_later(backfill.id)
      end
    end

    backfill.reload
    assert_equal GmailBackfill::STATUS_FAILED, backfill.status
    assert_match(/execution expired/, backfill.last_error)
    assert_not_nil backfill.failure_notified_at
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
  end

  test "skips inactive accounts" do
    @account.update!(active: false)
    backfill = GmailBackfill.create!(
      email_account: @account,
      start_on: 30.days.ago.to_date,
      status: GmailBackfill::STATUS_QUEUED
    )

    assert_no_difference -> { EmailMessage.count } do
      GmailBackfillJob.perform_now(backfill.id)
    end
    assert_equal GmailBackfill::STATUS_FAILED, backfill.reload.status
  end
end
