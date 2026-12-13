# frozen_string_literal: true

require "test_helper"

class LegacyRelabelServiceTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Relabel", email: "relabel@example.com")
    @dir = Rails.root.join("tmp/carnelian-artifacts-test-#{SecureRandom.hex(4)}")
  end

  teardown { FileUtils.rm_rf(@dir) if @dir && Dir.exist?(@dir) }

  test "dry_run counts the eight legacy labels and never treats Applications as legacy" do
    EmailMessage.create!(
      email_account: @account, remote_id: "leg-1", sender: "a@example.com",
      subject: "x", remote_labels_data: [ "Briefing", "INBOX" ]
    )
    EmailMessage.create!(
      email_account: @account, remote_id: "leg-2", sender: "b@example.com",
      subject: "y", remote_labels_data: [ "Applications", "Focus" ]
    )

    result = Carnelian::LegacyRelabelService.new(@account).dry_run!(artifact_dir: @dir)
    assert_equal 1, result.per_label["Briefing"]
    assert_equal 1, result.per_label["Focus"]
    assert_equal 0, result.per_label["Receipts"]
    assert_equal Carnelian::GmailLabels::LEGACY.sort, result.per_label.keys.sort
    refute_includes Carnelian::LegacyRelabelService::RELABEL_MAP.keys, "Applications"
    payload = JSON.parse(File.read(result.artifact_path))
    assert_equal "dry_run", payload["mode"]
  end
end
