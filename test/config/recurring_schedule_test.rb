# frozen_string_literal: true

require "test_helper"
require "fugit"

class RecurringScheduleTest < ActiveSupport::TestCase
  test "history sync and classify backfill recur every 60 seconds" do
    config = YAML.safe_load_file(Rails.root.join("config/recurring.yml"), aliases: true)

    %w[development production].each do |env|
      sync = config.fetch(env).fetch("periodic_email_sync")
      backfill = config.fetch(env).fetch("classify_backfill")

      assert_equal "BatchSyncAndTriageJob", sync.fetch("class")
      assert_equal "every 60 seconds", sync.fetch("schedule")
      assert_equal "ClassifyBackfillJob", backfill.fetch("class")
      assert_equal "every 60 seconds", backfill.fetch("schedule")
    end

    cron = Fugit.parse(config.dig("production", "periodic_email_sync", "schedule"))
    start = Time.utc(2026, 12, 29, 12, 0, 0)
    first = cron.next_time(start).to_t
    second = cron.next_time(first).to_t
    assert_equal 60, (second - first).to_i
  end
end
