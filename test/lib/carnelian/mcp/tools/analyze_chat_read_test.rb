# frozen_string_literal: true

require "test_helper"

class Carnelian::Mcp::Tools::AnalyzeChatReadTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Personal", email: "mcp_analyze@example.com", active: true)
    @outreach = EmailMessage.create!(
      email_account: @account,
      remote_id: "mcp-analyze-1",
      thread_id: "thread-mcp-analyze-1",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer @ Clera",
      body_plain: "Open role",
      snippet: "Open role",
      received_at: Time.utc(2026, 5, 10, 15, 0, 0)
    )
    @catalog = Carnelian::OpportunityCatalog.from_accounts([ @account ], year: 2026)
    @opportunity = @catalog.find(@outreach.id)
  end

  test "empty chat still returns required source" do
    response = Carnelian::Mcp::Tools::AnalyzeChatRead.call(opportunity_id: @outreach.id.to_s)
    refute response.error?

    payload = JSON.parse(response.content.first[:text])
    assert_equal [], payload["messages"]
    assert_equal @account.id, payload.dig("source", "email_account_id")
    assert_equal "mcp_analyze@example.com", payload.dig("source", "mailbox_email")
    assert_equal "Personal", payload.dig("source", "account_name")
  end

  test "returns persisted turns with source" do
    chat = AnalyzeChat.for_opportunity!(@opportunity)
    chat.append_turn!(user_content: "Is this real?", assistant_content: "Looks personalized.")

    response = Carnelian::Mcp::Tools::AnalyzeChatRead.call(opportunity_id: @outreach.id.to_s)
    refute response.error?

    payload = JSON.parse(response.content.first[:text])
    assert_equal 2, payload["messages"].size
    assert_equal %w[user assistant], payload["messages"].map { |m| m["role"] }
    assert_equal @account.id, payload.dig("source", "email_account_id")
  end

  test "missing opportunity returns tool error" do
    response = Carnelian::Mcp::Tools::AnalyzeChatRead.call(opportunity_id: "nope")
    assert response.error?
  end
end
