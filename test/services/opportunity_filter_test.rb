# frozen_string_literal: true

require "test_helper"

class OpportunityFilterTest < ActiveSupport::TestCase
  Candidate = Struct.new(:from_email, :kind, keyword_init: true)

  test "hides noreply and automation from the default opportunities queue" do
    human = Candidate.new(from_email: "alex@clera.ai", kind: "recruiter")
    noreply = Candidate.new(from_email: "noreply@jobs.example", kind: "recruiter")
    digest = Candidate.new(from_email: "alerts@board.example", kind: "automation")

    visible = Carnelian::OpportunityFilter.visible([ human, noreply, digest ])

    assert_equal [ human ], visible
    assert Carnelian::OpportunityFilter.automation?(noreply)
    assert Carnelian::OpportunityFilter.automation?(digest)
    refute Carnelian::OpportunityFilter.automation?(human)
  end

  test "reuses DeterministicRanker noreply patterns" do
    assert Carnelian::DeterministicRanker.noreply_like_address?("no-reply@example.com")
    assert Carnelian::DeterministicRanker.noreply_like_address?("careers@acme.com")
    refute Carnelian::DeterministicRanker.noreply_like_address?("sam@linq.com")
  end
end
