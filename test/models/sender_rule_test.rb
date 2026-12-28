# frozen_string_literal: true

require "test_helper"

class SenderRuleTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Rules", email: "rules@example.com")
  end

  test "upsert and match by exact email" do
    rule = SenderRule.upsert_for!(@account, sender: "News Bot <news@example.com>", destination: "briefing")

    assert_equal "news@example.com", rule.pattern
    assert_equal "email", rule.match_type
    assert_equal "briefing", rule.destination
    assert_equal rule, SenderRule.match_for(@account, "news@example.com")
  end

  test "match by domain pattern" do
    @account.sender_rules.create!(pattern: "@promo.biz", match_type: "domain", destination: "hold", source: "manual")

    matched = SenderRule.match_for(@account, "deals@promo.biz")
    assert_not_nil matched
    assert_equal "hold", matched.destination
  end

  test "email match takes precedence over domain" do
    @account.sender_rules.create!(pattern: "@example.com", match_type: "domain", destination: "hold", source: "manual")
    specific = SenderRule.upsert_for!(@account, sender: "vip@example.com", destination: "focus")

    assert_equal specific, SenderRule.match_for(@account, "vip@example.com")
  end

  test "normalizes legacy destinations on save" do
    rule = SenderRule.upsert_for!(@account, sender: "old@example.com", destination: "later")
    assert_equal "hold", rule.destination
  end

  test "optional target label must be a current non-recruiter category" do
    rule = SenderRule.upsert_for!(@account, sender: "events@example.com", destination: "hold", target_label: "Events")
    assert_equal "Events", rule.target_label

    rule.target_label = "Recruiters"
    assert_not rule.valid?
  end
end
