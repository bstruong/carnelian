# frozen_string_literal: true

require "test_helper"

class ErrorSubscriberTest < ActiveSupport::TestCase
  setup do
    Carnelian::Notifications::NtfyService.sent_notifications = []
    Carnelian::Notifications::NtfyService.clear_unhandled_exception_alerts!
    ENV["NTFY_URL"] = "http://ntfy.test/watchtower-alerts"
    @subscriber = Carnelian::Monitoring::ErrorSubscriber.new
  end

  teardown do
    ENV.delete("NTFY_URL")
    Carnelian::Notifications::NtfyService.clear_unhandled_exception_alerts!
    Carnelian::Notifications::NtfyService.clear_failed_job_alert!("BoomJob")
  end

  test "reports unhandled exceptions to ntfy and rate-limits" do
    error = RuntimeError.new("boom from request")
    @subscriber.report(error, handled: false, severity: :error, context: {}, source: "application")
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
    assert_includes Carnelian::Notifications::NtfyService.sent_notifications.first[:title], "RuntimeError"

    @subscriber.report(error, handled: false, severity: :error, context: {}, source: "application")
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
  end

  test "skips handled errors" do
    @subscriber.report(RuntimeError.new("ignored"), handled: true, severity: :warning, context: {}, source: "application")
    assert_empty Carnelian::Notifications::NtfyService.sent_notifications
  end

  test "skips errors already alerted as failed jobs" do
    failed = Struct.new(:job, :exception_class, :message, :error).new(
      Struct.new(:class_name, :queue_name).new("BoomJob", "default"),
      "RuntimeError",
      "job boom",
      nil
    )
    Carnelian::Notifications::NtfyService.notify_failed_job!(failed)

    @subscriber.report(RuntimeError.new("job boom"), handled: false, severity: :error, context: {}, source: "application")
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
    assert_includes Carnelian::Notifications::NtfyService.sent_notifications.first[:title], "job failed"
  end
end
