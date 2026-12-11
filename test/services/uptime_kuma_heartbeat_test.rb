# frozen_string_literal: true

require "test_helper"

class UptimeKumaHeartbeatTest < ActiveSupport::TestCase
  setup do
    Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings = []
    @previous = ENV["UPTIME_KUMA_PUSH_URL_SYNC"]
  end

  teardown do
    if @previous
      ENV["UPTIME_KUMA_PUSH_URL_SYNC"] = @previous
    else
      ENV.delete("UPTIME_KUMA_PUSH_URL_SYNC")
    end
    Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings = []
  end

  test "ping is a no-op when push URL is unset" do
    ENV.delete("UPTIME_KUMA_PUSH_URL_SYNC")
    assert_nil Carnelian::Monitoring::UptimeKumaHeartbeat.ping_sync!
    assert_empty Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings
  end

  test "ping records a test ping when URL is set" do
    ENV["UPTIME_KUMA_PUSH_URL_SYNC"] = "http://kuma.test/api/push/token"
    assert_equal true, Carnelian::Monitoring::UptimeKumaHeartbeat.ping_sync!
    assert_equal 1, Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings.size
    assert_equal "http://kuma.test/api/push/token",
      Carnelian::Monitoring::UptimeKumaHeartbeat.sent_pings.first[:url]
  end
end
