# frozen_string_literal: true

require "test_helper"

class Carnelian::Mcp::Tools::OpportunitiesSearchTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Personal", email: "mcp_search@example.com", active: true)
    @outreach = EmailMessage.create!(
      email_account: @account,
      remote_id: "mcp-search-1",
      thread_id: "thread-mcp-search-1",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer role — quick chat?",
      body_plain: "I'm a technical recruiter with an open senior Rails role.",
      snippet: "Agency recruiter outreach",
      received_at: Time.utc(2026, 3, 15, 18, 0, 0)
    )
  end

  test "returns rows with required source mailbox fields" do
    response = Carnelian::Mcp::Tools::OpportunitiesSearch.call(year: 2026)
    refute response.error?

    rows = JSON.parse(response.content.first[:text])
    assert_equal 1, rows.size
    row = rows.first

    assert_equal @outreach.id.to_s, row["id"]
    assert_equal @account.id, row.dig("source", "email_account_id")
    assert_equal "mcp_search@example.com", row.dig("source", "mailbox_email")
    assert_equal "Personal", row.dig("source", "account_name")
  end

  test "empty result is empty array not error" do
    response = Carnelian::Mcp::Tools::OpportunitiesSearch.call(year: 2026, query: "zzzz-no-match")
    refute response.error?
    assert_equal [], JSON.parse(response.content.first[:text])
  end

  test "invalid limit returns tool error" do
    response = Carnelian::Mcp::Tools::OpportunitiesSearch.call(limit: 0)
    assert response.error?
    assert_match(/limit/i, response.content.first[:text])
  end

  test "invalid year returns tool error" do
    response = Carnelian::Mcp::Tools::OpportunitiesSearch.call(year: "nope")
    assert response.error?
    assert_match(/invalid year/i, response.content.first[:text])
  end
end
