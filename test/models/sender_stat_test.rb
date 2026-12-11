# frozen_string_literal: true

require "test_helper"

class SenderStatTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Stats", email: "stats@example.com")
  end

  test "record_sighting increments counters" do
    SenderStat.record_sighting!(@account, "Ada <ada@example.com>", focus: true)
    SenderStat.record_sighting!(@account, "ada@example.com", focus: false)

    stat = @account.sender_stats.find_by(address: "ada@example.com")
    assert_equal 2, stat.seen_count
    assert_equal 1, stat.focus_count
  end
end
