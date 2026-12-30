# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class EvalStatsSnapshotTest < ActiveSupport::TestCase
  test "returns nil when no eval report is configured" do
    assert_nil Carnelian::Eval::StatsSnapshot.latest("")
  end

  test "reads the latest on-host eval report for the stats screen hook" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "report.json")
      File.write(path, { accuracy: 0.92, needs_review_rate: 0.11 }.to_json)
      snapshot = Carnelian::Eval::StatsSnapshot.latest(path)
      assert_in_delta 0.92, snapshot["accuracy"], 0.0001
      assert_in_delta 0.11, snapshot["needs_review_rate"], 0.0001
    end
  end
end
