# frozen_string_literal: true

require "test_helper"

class SyncServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Sync Test", email: "sync_test@example.com")
  end

  test "syncs messages from client and persists them without duplicates" do
    service = Carnelian::SyncService.new(@account)

    assert_difference -> { @account.email_messages.count }, 5 do
      service.sync!(limit: 10)
    end

    assert_not_nil @account.last_synced_at
    assert @account.reload.sync_cursor.present?

    # Second sync should be idempotent
    assert_no_difference -> { @account.email_messages.count } do
      service.sync!(limit: 10)
    end

    homelab_msg = @account.email_messages.find_by(remote_id: "msg-p1-homelab-001")
    assert_not_nil homelab_msg
    assert_equal "homelab-alerts@example.local", homelab_msg.sender
    assert_includes homelab_msg.subject, "lab-node k3s NVMe pool exhausted"
    assert_equal "pass (example.local: domain of homelab-alerts@example.local designates 10.0.0.10 as permitted sender)", homelab_msg.raw_headers_data["Received-SPF"]
  end

  test "incremental sync preserves Gmail categories and refreshes read and inbox state" do
    service = Carnelian::SyncService.new(@account)
    service.sync!(limit: 10)
    message = @account.email_messages.find_by!(remote_id: "msg-newsletter-promo-005")

    # Simulate external Gmail archive/read without product apply_labels (which forbids INBOX/UNREAD removes).
    fixture = @account.client.fetch_full_message(message.remote_id)
    fixture[:remote_labels] = (Array(fixture[:remote_labels]) + [ "CATEGORY_PROMOTIONS" ] - %w[INBOX UNREAD]).uniq
    service.sync!(limit: 10)

    labels = message.reload.remote_labels_data
    assert_includes labels, "CATEGORY_PROMOTIONS"
    assert_not_includes labels, "INBOX"
    assert_not_includes labels, "UNREAD"
  end

  test "full backfill ignores history cursor and uses search query" do
    service = Carnelian::SyncService.new(@account)
    service.sync!(limit: 10)
    cursor = @account.reload.sync_cursor
    assert cursor.present?

    messages = service.sync!(limit: 10, full: true, query: "newer_than:90d")
    assert_equal 5, messages.size
    assert_equal cursor, @account.reload.sync_cursor
  end
end
