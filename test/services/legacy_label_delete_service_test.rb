# frozen_string_literal: true

require "test_helper"

class LegacyLabelDeleteServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "DeleteGate", email: "deletegate@example.com")
    @dir = Rails.root.join("tmp/carnelian-artifacts-test-#{SecureRandom.hex(4)}")
    @client = Carnelian::Gmail::Factory.for(@account)
  end

  teardown { FileUtils.rm_rf(@dir) if @dir && Dir.exist?(@dir) }

  test "delete requires confirm, verify, and only allowlisted labels" do
    briefing = EmailMessage.create!(
      email_account: @account, remote_id: "del-1", sender: "a@example.com",
      subject: "x", remote_labels_data: [ "Briefing", "Digests", "INBOX", "UNREAD" ]
    )
    EmailMessage.create!(
      email_account: @account, remote_id: "del-2", sender: "b@example.com",
      subject: "y", remote_labels_data: [ "Focus", "INBOX" ]
    )

    service = Carnelian::LegacyLabelDeleteService.new(@account, client: @client)
    assert_raises(ArgumentError) { service.delete!(confirm: "no", artifact_dir: @dir) }

    assert_raises(ArgumentError) { service.delete!(confirm: "DELETE_LEGACY", artifact_dir: @dir) }
    assert_includes briefing.reload.remote_labels_data, "Briefing"
    assert_includes briefing.remote_labels_data, "Digests"
    assert_empty @client.deleted_labels
  end

  test "delete verify gate and strip resolve Label_* ids" do
    briefing = EmailMessage.create!(
      email_account: @account, remote_id: "del-id-1", sender: "a@example.com",
      subject: "x", remote_labels_data: [ "Label_23", "Label_8", "INBOX", "UNREAD" ]
    )
    EmailMessage.create!(
      email_account: @account, remote_id: "del-id-2", sender: "b@example.com",
      subject: "y", remote_labels_data: [ "Label_21", "INBOX" ]
    )

    service = Carnelian::LegacyLabelDeleteService.new(@account, client: @client)
    dry = service.dry_run!(artifact_dir: @dir)
    assert_equal 1, dry.counts["Briefing"]
    assert_equal 1, dry.counts["Focus"]

    assert_raises(ArgumentError) { service.delete!(confirm: "DELETE_LEGACY", artifact_dir: @dir) }
    assert_includes briefing.reload.remote_labels_data, "Label_23"
    assert_includes briefing.remote_labels_data, "Label_8"
    assert_includes briefing.remote_labels_data, "INBOX"
  end
end
