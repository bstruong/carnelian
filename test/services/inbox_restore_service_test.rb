# frozen_string_literal: true

require "test_helper"

class InboxRestoreServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Restore", email: "restore@example.com")
    @artifact_dir = Rails.root.join("tmp/carnelian-artifacts-test-#{SecureRandom.hex(4)}")
  end

  teardown do
    FileUtils.rm_rf(@artifact_dir) if @artifact_dir && Dir.exist?(@artifact_dir)
  end

  test "dry_run counts candidates exclusions and already-inbox" do
    candidate = create_left_inbox!("cand-1", "news@example.com", labels: [ "UNREAD", "Briefing" ])
    create_left_inbox!("goog-1", "no-reply@accounts.google.com", labels: [ "UNREAD", "Security" ])
    create_left_inbox!("in-1", "keep@example.com", labels: [ "INBOX", "UNREAD" ])

    result = Carnelian::InboxRestoreService.new(@account).dry_run!(artifact_dir: @artifact_dir)

    assert_equal 1, result.candidate_count
    assert_equal 1, result.excluded_google_security_count
    assert_equal 1, result.already_inbox_count
    assert_equal [ candidate.email_message.remote_id ], result.sample_remote_ids
    payload = JSON.parse(File.read(result.artifact_path))
    assert_equal "dry_run", payload["mode"]
    assert_equal 1, payload["candidate_count"]
  end

  test "apply adds INBOX only, skips exclusions, requires confirm, is resumable" do
    client = Carnelian::Gmail::Factory.for(@account)
    candidate = create_left_inbox!("cand-2", "news@example.com", labels: [ "UNREAD", "Digests" ])
    google = create_left_inbox!("goog-2", "noreply-accounts@google.com", labels: [ "UNREAD", "Security" ])
    create_left_inbox!("in-2", "keep@example.com", labels: [ "INBOX", "UNREAD" ])

    service = Carnelian::InboxRestoreService.new(@account, client: client)
    assert_raises(ArgumentError) { service.apply!(confirm: "nope", artifact_dir: @artifact_dir) }

    result = service.apply!(confirm: "restore", artifact_dir: @artifact_dir, batch_size: 10)
    assert_equal 1, result.restored_count
    assert_equal 0, result.failed_count
    candidate.reload
    assert_equal false, candidate.left_inbox
    assert_includes candidate.email_message.reload.remote_labels_data, "INBOX"
    assert_includes candidate.email_message.remote_labels_data, "UNREAD"
    assert_equal true, google.reload.left_inbox
    assert_equal 1, client.applied_labels_log.count { |e| e[:add_labels] == [ "INBOX" ] && e[:remove_labels] == [] }

    second = service.apply!(confirm: "restore", artifact_dir: @artifact_dir)
    assert_equal 0, second.candidate_count
    assert_equal 0, second.restored_count
    assert_equal "apply", JSON.parse(File.read(result.artifact_path))["mode"]
  end

  private

  def create_left_inbox!(remote_id, sender, labels:)
    message = EmailMessage.create!(
      email_account: @account, remote_id: remote_id, sender: sender,
      subject: "Restore #{remote_id}", remote_labels_data: labels
    )
    TriageRecord.create!(
      email_account: @account, email_message: message, category: "Digests",
      urgency: "P4", confidence: 0.9, status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "briefing", left_inbox: true, applied_labels_data: [ "Digests" ]
    )
  end
end
