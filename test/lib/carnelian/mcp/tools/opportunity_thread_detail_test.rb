# frozen_string_literal: true

require "test_helper"

class Carnelian::Mcp::Tools::OpportunityThreadDetailTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Work", email: "mcp_thread@example.com", active: true)
    @outreach = EmailMessage.create!(
      email_account: @account,
      remote_id: "mcp-thread-1",
      thread_id: "thread-mcp-thread-1",
      sender: "Sam Ortiz <sam@linq.com>",
      subject: "FDE role — would love to intro",
      body_plain: "I'm a recruiter hiring a forward-deployed engineer." + ("x" * 4_000),
      snippet: "Older outreach",
      received_at: Time.utc(2026, 4, 1, 12, 0, 0)
    )
  end

  test "returns opportunity summary with source and truncated bodies" do
    response = Carnelian::Mcp::Tools::OpportunityThreadDetail.call(opportunity_id: @outreach.id.to_s)
    refute response.error?

    payload = JSON.parse(response.content.first[:text])
    assert_equal @outreach.id.to_s, payload.dig("opportunity", "id")
    assert_equal @account.id, payload.dig("source", "email_account_id")
    assert_equal "mcp_thread@example.com", payload.dig("source", "mailbox_email")
    assert_equal "Work", payload.dig("source", "account_name")
    assert_equal @account.id, payload.dig("opportunity", "source", "email_account_id")

    assert payload["message_count"] >= 1
    body = payload.dig("messages", 0, "body_plain").to_s
    assert_operator body.length, :<=, Carnelian::Mcp::OpportunityPresenter::BODY_PLAIN_CAP
    assert_operator @outreach.body_plain.length, :>, Carnelian::Mcp::OpportunityPresenter::BODY_PLAIN_CAP
  end

  test "missing opportunity returns tool error" do
    response = Carnelian::Mcp::Tools::OpportunityThreadDetail.call(opportunity_id: "missing-id")
    assert response.error?
    assert_match(/not found or hidden/i, response.content.first[:text])
  end
end
