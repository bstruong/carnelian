# frozen_string_literal: true

require "test_helper"

class LegacyLabelDeleteServiceTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "DeleteGate", email: "deletegate@example.com")
    @dir = Rails.root.join("tmp/carnelian-artifacts-test-#{SecureRandom.hex(4)}")
  end

  teardown { FileUtils.rm_rf(@dir) if @dir && Dir.exist?(@dir) }

  test "dry_run reports empty vs nonempty legacy labels and delete stays gated" do
    EmailMessage.create!(
      email_account: @account, remote_id: "del-1", sender: "a@example.com",
      subject: "x", remote_labels_data: [ "Focus", "INBOX" ]
    )

    result = Carnelian::LegacyLabelDeleteService.new(@account).dry_run!(artifact_dir: @dir)
    assert_includes result.nonempty_labels, "Focus"
    assert_includes result.empty_labels, "Receipts"
    assert_equal 8, result.counts.size
    refute_includes Carnelian::LegacyLabelDeleteService::ALLOWLIST, "Applications"

    service = Carnelian::LegacyLabelDeleteService.new(@account)
    assert_raises(ArgumentError) { service.delete!(confirm: "no") }
    err = assert_raises(RuntimeError) { service.delete!(confirm: "DELETE_LEGACY") }
    assert_match(/gated/i, err.message)
  end
end
