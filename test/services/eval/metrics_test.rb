# frozen_string_literal: true

require "test_helper"

class EvalMetricsTest < ActiveSupport::TestCase
  test "reports per-label precision recall accuracy and Needs-review rate" do
    rows = [
      { gold: [ "Security" ], pred: [ "Security" ], needs_review: false },
      { gold: [ "Digests" ], pred: [ "Security" ], needs_review: false },
      { gold: [ "Digests" ], pred: [], needs_review: true }
    ]
    report = Carnelian::Eval::Metrics.score(rows)

    assert_in_delta 1.0 / 3.0, report[:accuracy], 0.0001
    assert_in_delta 1.0 / 3.0, report[:needs_review_rate], 0.0001
    assert_in_delta 0.5, report[:per_label]["Security"][:precision], 0.0001
    assert_in_delta 1.0, report[:per_label]["Security"][:recall], 0.0001
    assert_in_delta 0.0, report[:per_label]["Digests"][:precision], 0.0001
    assert_in_delta 0.0, report[:per_label]["Digests"][:recall], 0.0001
  end

  test "fails loud when there are no eval rows" do
    error = assert_raises(Carnelian::Eval::Metrics::Error) { Carnelian::Eval::Metrics.score([]) }
    assert_match(/empty/, error.message)
  end
end
