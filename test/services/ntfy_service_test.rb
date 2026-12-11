# frozen_string_literal: true

require "test_helper"

class NtfyServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Notifications::NtfyService.sent_notifications = []
    ENV["NTFY_URL"] = "http://ntfy.test/watchtower-alerts"
    @account = EmailAccount.create!(name: "Ntfy Test", email: "ntfy_test@example.com")
    @msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "m-ntfy-1",
      sender: "alerts@example.com",
      subject: "Test Push Subject"
    )
    @record = TriageRecord.create!(
      email_account: @account,
      email_message: @msg,
      category: "production_alert",
      urgency: "P1",
      confidence: 0.99,
      action_required: true,
      summary: "High priority outage detected",
      suggested_labels_data: ["Action/P1-Urgent"],
      status: TriageRecord::STATUS_PENDING_APPROVAL
    )
  end

  teardown do
    ENV.delete("NTFY_URL")
    ENV.delete("APP_HOST")
    Carnelian::Notifications::NtfyService.clear_inference_unreachable_alert!
    Carnelian::Notifications::NtfyService.clear_unhandled_exception_alerts!
    Carnelian::Notifications::NtfyService.clear_failed_job_alert!("BoomJob")
  end

  test "formats high-priority notification with tags and action link" do
    payload = Carnelian::Notifications::NtfyService.notify_triage!(@record)

    assert_equal 5, payload[:priority]
    assert_includes payload[:tags], "rotating_light"
    assert_includes payload[:title], "[P1] Ntfy Test: Test Push Subject"
    assert_includes payload[:message], "From: alerts@example.com"
    assert_equal "view", payload[:actions].first[:action]
    assert_includes payload[:actions].first[:url], "#review-#{@record.id}"
  end

  test "sync failure alert includes account, error, and email_accounts link" do
    ENV["APP_HOST"] = "https://carnelian-mcp.example.ts.net"
    @account.mark_sync_failed!("Net::OpenTimeout: execution expired")

    payload = Carnelian::Notifications::NtfyService.notify_sync_failure!(@account.reload)

    assert_includes payload[:title], "ntfy_test@example.com"
    assert_includes payload[:message], "execution expired"
    assert_equal "https://carnelian-mcp.example.ts.net/email_accounts", payload[:actions].first[:url]
    assert_not_nil @account.reload.sync_failure_notified_at
  end

  test "sync failure alert de-duplicates within a failure streak" do
    @account.mark_sync_failed!("boom")
    Carnelian::Notifications::NtfyService.notify_sync_failure!(@account.reload)
    first = @account.reload.sync_failure_notified_at

    @account.mark_sync_failed!("boom again")
    assert_nil Carnelian::Notifications::NtfyService.notify_sync_failure!(@account.reload)
    assert_equal first, @account.reload.sync_failure_notified_at
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
  end

  test "sync failure is a no-op when NTFY_URL is unset" do
    ENV.delete("NTFY_URL")
    @account.mark_sync_failed!("offline")

    assert_nil Carnelian::Notifications::NtfyService.notify_sync_failure!(@account.reload)
    assert_nil @account.reload.sync_failure_notified_at
    assert_empty Carnelian::Notifications::NtfyService.sent_notifications
  end

  test "inference unreachable alert includes endpoint, de-dupes, and clears" do
    ENV["APP_HOST"] = "https://carnelian-mcp.example.ts.net"
    endpoint = "http://jarvis.jarvis.svc.cluster.local:8080/v1"

    payload = Carnelian::Notifications::NtfyService.notify_inference_unreachable!(endpoint: endpoint)
    assert_equal "Carnelian inference unreachable", payload[:title]
    assert_includes payload[:message], endpoint
    assert_includes payload[:message], "jarvis-session.sh begin carnelian"
    assert_equal ENV["APP_HOST"], payload[:actions].first[:url]
    assert_nil Carnelian::Notifications::NtfyService.notify_inference_unreachable!(endpoint: endpoint)
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size

    Carnelian::Notifications::NtfyService.clear_inference_unreachable_alert!
    assert_equal "Carnelian inference unreachable",
      Carnelian::Notifications::NtfyService.notify_inference_unreachable!(endpoint: endpoint)[:title]
  end

  test "inference unreachable is a no-op when NTFY_URL is unset" do
    ENV.delete("NTFY_URL")
    assert_nil Carnelian::Notifications::NtfyService.notify_inference_unreachable!(endpoint: "http://127.0.0.1:8080/v1")
    assert_empty Carnelian::Notifications::NtfyService.sent_notifications
  end

  test "backfill failure alert includes range and de-dupes" do
    ENV["APP_HOST"] = "https://carnelian-mcp.example.ts.net"
    backfill = GmailBackfill.create!(
      email_account: @account,
      start_on: Date.new(2026, 9, 1),
      end_on: Date.new(2026, 9, 30),
      status: GmailBackfill::STATUS_FAILED,
      last_error: "quota exceeded",
      fetched_count: 12,
      new_count: 4,
      skipped_count: 8,
      error_count: 1,
      triaged_count: 4
    )

    payload = Carnelian::Notifications::NtfyService.notify_backfill_failure!(backfill)
    assert_includes payload[:title], "ntfy_test@example.com"
    assert_includes payload[:message], "quota exceeded"
    assert_includes payload[:message], "2026-09-01"
    assert_equal "https://carnelian-mcp.example.ts.net/email_accounts", payload[:actions].first[:url]
    assert_not_nil backfill.reload.failure_notified_at

    assert_nil Carnelian::Notifications::NtfyService.notify_backfill_failure!(backfill.reload)
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
  end

  test "failed job alert de-duplicates per job class streak" do
    ENV["APP_HOST"] = "https://carnelian-mcp.example.ts.net"
    failed = Struct.new(:job, :exception_class, :message, :error).new(
      Struct.new(:class_name, :queue_name).new("BoomJob", "default"),
      "RuntimeError",
      "forced failure",
      nil
    )

    payload = Carnelian::Notifications::NtfyService.notify_failed_job!(failed)
    assert_equal "Carnelian job failed: BoomJob", payload[:title]
    assert_includes payload[:message], "RuntimeError"
    assert_equal "https://carnelian-mcp.example.ts.net/jobs", payload[:actions].first[:url]

    assert_nil Carnelian::Notifications::NtfyService.notify_failed_job!(failed)
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size

    Carnelian::Notifications::NtfyService.clear_failed_job_alert!("BoomJob")
    assert_equal "Carnelian job failed: BoomJob",
      Carnelian::Notifications::NtfyService.notify_failed_job!(failed)[:title]
  end

  test "unhandled exception alert rate-limits by fingerprint" do
    error = RuntimeError.new("unexpected wire tripped")
    payload = Carnelian::Notifications::NtfyService.notify_unhandled_exception!(error)
    assert_includes payload[:title], "RuntimeError"
    assert_includes payload[:message], "unexpected wire tripped"

    assert_nil Carnelian::Notifications::NtfyService.notify_unhandled_exception!(error)
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
  end
end
