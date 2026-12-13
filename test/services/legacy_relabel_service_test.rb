# frozen_string_literal: true

require "test_helper"

class LegacyRelabelServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Relabel", email: "relabel@example.com")
    @dir = Rails.root.join("tmp/carnelian-artifacts-test-#{SecureRandom.hex(4)}")
    @client = Carnelian::Gmail::Factory.for(@account)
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

  test "apply adds Digests for Briefing, mutes Ignore, verify requires mapped labels" do
    briefing = EmailMessage.create!(
      email_account: @account, remote_id: "br-1", sender: "a@example.com",
      subject: "brief", remote_labels_data: [ "Briefing", "UNREAD" ]
    )
    TriageRecord.create!(
      email_account: @account, email_message: briefing, category: "newsletter",
      urgency: "P4", confidence: 0.9, status: TriageRecord::STATUS_AUTO_LABELED, destination: "briefing"
    )
    ignore = EmailMessage.create!(
      email_account: @account, remote_id: "ig-1", sender: "c@example.com",
      subject: "ignore", remote_labels_data: [ "Ignore", "UNREAD" ]
    )
    TriageRecord.create!(
      email_account: @account, email_message: ignore, category: "spam",
      urgency: "P4", confidence: 0.9, status: TriageRecord::STATUS_AUTO_LABELED, destination: "hold"
    )

    service = Carnelian::LegacyRelabelService.new(@account, client: @client)
    assert_raises(ArgumentError) { service.apply!(confirm: "nope", artifact_dir: @dir) }
    result = service.apply!(confirm: "relabel", artifact_dir: @dir, batch_size: 10)
    assert_equal 1, result.added_count
    assert_includes briefing.reload.remote_labels_data, "Digests"
    assert_includes briefing.remote_labels_data, "UNREAD"
    assert_equal "mute", ignore.triage_record.reload.destination
    assert_equal true, service.verify!(artifact_dir: @dir).ok
  end

  test "dry_run apply verify resolve Label_* ids via Gmail catalog" do
    EmailMessage.create!(
      email_account: @account, remote_id: "id-br", sender: "a@example.com",
      subject: "brief-id", remote_labels_data: [ "Label_23", "UNREAD" ]
    )
    EmailMessage.create!(
      email_account: @account, remote_id: "id-skip", sender: "b@example.com",
      subject: "already", remote_labels_data: [ "Label_23", "Label_8" ]
    )
    EmailMessage.create!(
      email_account: @account, remote_id: "id-ig", sender: "c@example.com",
      subject: "ignore-id", remote_labels_data: [ "Label_24", "UNREAD" ]
    )
    needing = EmailMessage.find_by!(remote_id: "id-br")
    TriageRecord.create!(
      email_account: @account, email_message: needing, category: "newsletter",
      urgency: "P4", confidence: 0.9, status: TriageRecord::STATUS_AUTO_LABELED, destination: "briefing"
    )
    ignore = EmailMessage.find_by!(remote_id: "id-ig")
    TriageRecord.create!(
      email_account: @account, email_message: ignore, category: "spam",
      urgency: "P4", confidence: 0.9, status: TriageRecord::STATUS_AUTO_LABELED, destination: "hold"
    )

    service = Carnelian::LegacyRelabelService.new(@account, client: @client)
    dry = service.dry_run!(artifact_dir: @dir)
    assert_equal 2, dry.per_label["Briefing"]
    assert_equal 1, dry.per_label["Ignore"]

    before = service.verify!(artifact_dir: @dir)
    assert_equal false, before.ok
    assert_equal 1, before.unmapped_required_count

    applied = service.apply!(confirm: "relabel", artifact_dir: @dir, batch_size: 10)
    assert_equal 1, applied.added_count
    assert_includes needing.reload.remote_labels_data, "Digests"
    assert_equal "mute", ignore.triage_record.reload.destination
    assert_equal true, service.verify!(artifact_dir: @dir).ok
  end
end
