# frozen_string_literal: true

require "test_helper"

class DefaultSenderRulesTest < ActiveSupport::TestCase
  test "catalog upserts domain focus rules idempotently" do
    account = EmailAccount.create!(name: "Seed", email: "seed-rules@example.com")
    n = Carnelian::DefaultSenderRules.apply!(account)
    assert_operator n, :>=, 6
    assert_equal n, account.sender_rules.count
    assert_equal n, Carnelian::DefaultSenderRules.apply!(account)
    assert_equal n, account.sender_rules.reload.count

    msg = EmailMessage.create!(
      email_account: account, remote_id: "r-seed-rec",
      sender: "Jordan Lee <jordan.lee@talentco.example>",
      subject: "Intro: Staff Engineer role"
    )
    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "focus", decision.destination
    assert_match(/Sender training rule/, decision.reasons.first)
  end
end
