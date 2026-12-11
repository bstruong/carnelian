# frozen_string_literal: true

require "test_helper"

class TriageScorerTest < ActiveSupport::TestCase
  FIXTURE = Rails.root.join("test/fixtures/files/triage_cases.json")
  REQUIRED = %w[
    security_account ops_true application recruiter_human
    linkedin_human linkedin_auto newsletter receipt spam_job_alert interview
  ].freeze

  test "golden fixtures cover classes with synthetic senders only" do
    assert FIXTURE.exist?
    cases = JSON.parse(FIXTURE.read)
    assert_operator cases.size, :>=, 20
    classes = cases.map { |c| c.fetch("class") }.uniq
    REQUIRED.each { |k| assert_includes classes, k }
    cases.each do |c|
      from = c.fetch("from")
      refute_match(/@(gmail|googlemail)\.com\z/i, SenderRule.extract_address(from), c["id"])
      refute_match(/\bbstruong\b|\bbhtruong\b/i, [ from, c["subject"], c["body"] ].join(" "), c["id"])
      assert c.dig("expect", "destination").present?, c["id"]
    end
  end

  test "TriageScorer reports per-class precision/recall" do
    report = Carnelian::TriageScorer.score_file(FIXTURE)
    assert_operator report[:total], :>=, 20
    assert report[:macro].key?(:precision) && report[:macro].key?(:recall)
    %w[newsletter receipt spam_job_alert].each do |klass|
      m = report[:per_class][klass]
      assert m, klass
      assert_operator m[:precision], :>=, 0.99, "#{klass} precision #{m[:precision]}"
      assert_operator m[:recall], :>=, 0.99, "#{klass} recall #{m[:recall]}"
    end
  end
end
