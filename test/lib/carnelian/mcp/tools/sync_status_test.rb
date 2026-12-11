# frozen_string_literal: true

require "test_helper"

class Carnelian::Mcp::Tools::SyncStatusTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(
      name: "Personal",
      email: "mcp_sync@example.com",
      active: true,
      last_synced_at: Time.utc(2026, 6, 1, 12, 0, 0),
      last_sync_status: EmailAccount::SYNC_STATUS_OK,
      access_token: "secret-access",
      refresh_token: "secret-refresh",
      client_secret: "secret-client"
    )
    EmailAccount.create!(name: "Other", email: "mcp_sync_other@example.com", active: true)
    3.times do |i|
      EmailMessage.create!(
        email_account: @account,
        remote_id: "mcp-sync-msg-#{i}",
        sender: "recruiter@example.com",
        subject: "Role #{i}",
        received_at: Time.utc(2026, 6, 1, 11, i, 0)
      )
    end
  end

  test "lists active accounts without secrets and includes message_count" do
    response = Carnelian::Mcp::Tools::SyncStatus.call
    refute response.error?

    payload = JSON.parse(response.content.first[:text])
    assert_equal true, payload["configured"]
    assert_equal 2, payload["account_count"]

    emails = payload["accounts"].map { |r| r["email"] }
    assert_includes emails, "mcp_sync@example.com"

    row = payload["accounts"].find { |r| r["email"] == "mcp_sync@example.com" }
    assert_equal 3, row["message_count"]
    assert_equal "ok", row["last_sync_status"]
    assert_nil row["last_sync_error"]

    blob = response.content.first[:text]
    refute_includes blob, "secret-access"
    refute_includes blob, "secret-refresh"
    refute_includes blob, "secret-client"
    refute_includes blob, "access_token"
    refute_includes blob, "refresh_token"
  end

  test "filters by email" do
    response = Carnelian::Mcp::Tools::SyncStatus.call(email: "mcp_sync@example.com")
    payload = JSON.parse(response.content.first[:text])

    assert_equal 1, payload["accounts"].size
    assert_equal "mcp_sync@example.com", payload["accounts"].first["email"]
    assert_equal "ok", payload["accounts"].first["last_sync_status"]
    assert_equal false, payload["accounts"].first["sync_in_progress"]
    assert_equal true, payload["configured"]
  end

  test "reports no accounts configured instead of empty array" do
    EmailAccount.destroy_all

    response = Carnelian::Mcp::Tools::SyncStatus.call
    payload = JSON.parse(response.content.first[:text])

    assert_equal [], payload["accounts"]
    assert_equal 0, payload["account_count"]
    assert_equal false, payload["configured"]
    assert_match(/No Gmail accounts configured/i, payload["message"])
  end

  test "reports explicit miss when email filter matches nothing" do
    response = Carnelian::Mcp::Tools::SyncStatus.call(email: "missing@example.com")
    payload = JSON.parse(response.content.first[:text])

    assert_equal [], payload["accounts"]
    assert_equal false, payload["configured"]
    assert_match(/No active account matching email/i, payload["message"])
  end
end
