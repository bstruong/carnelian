# frozen_string_literal: true

require "test_helper"

class SenderRulesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @account = EmailAccount.create!(name: "Train Ctrl", email: "train_ctrl@example.com")
  end

  test "index renders trainings page" do
    get sender_rules_path
    assert_response :success
    assert_select ".page-title", text: "Sender trainings"
  end

  test "creates email and domain rules" do
    post sender_rules_path, params: {
      email_account_id: @account.id,
      pattern: "friend@example.com",
      destination: "focus"
    }
    assert_redirected_to sender_rules_path
    assert_equal "focus", @account.sender_rules.find_by(pattern: "friend@example.com").destination

    post sender_rules_path, params: {
      email_account_id: @account.id,
      pattern: "@spam.test",
      destination: "suspect"
    }
    assert_equal "domain", @account.sender_rules.find_by(pattern: "@spam.test").match_type
  end

  test "destroys rule" do
    rule = SenderRule.upsert_for!(@account, sender: "gone@example.com", destination: "hold")
    assert_difference -> { SenderRule.count }, -1 do
      delete sender_rule_path(rule)
    end
    assert_redirected_to sender_rules_path
  end
end
