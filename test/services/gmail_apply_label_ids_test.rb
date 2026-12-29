# frozen_string_literal: true

require "test_helper"

class GmailApplyLabelIdsTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Apply Ids", email: "apply-ids@example.com")
    @client = @account.client
  end

  test "apply_label_ids returns confirmed ids from modify" do
    confirmed = @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [ "Label_8" ], remove_ids: [])

    assert_includes confirmed, "Label_8"
    log = @client.applied_labels_log.last
    assert_equal [ "Label_8" ], log[:add_labels]
  end

  test "apply_label_ids refuses unknown ids and does not invent labels" do
    assert_raises(ArgumentError) do
      @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [ "Label_missing" ], remove_ids: [])
    end
    assert_empty @client.applied_labels_log
  end

  test "name-based label writes are refused" do
    assert_raises(ArgumentError) { @client.apply_labels(remote_id: "msg-p1-homelab-001", add_labels: [ "Digests" ]) }
    assert_raises(ArgumentError) { @client.batch_add_labels([ "msg-p1-homelab-001" ], add_labels: [ "Digests" ]) }
    assert_empty @client.applied_labels_log
  end

  test "apply_label_ids refuses removals without apply-time provenance" do
    assert_raises(ArgumentError) do
      @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [], remove_ids: [ "Label_8" ])
    end
    assert_empty @client.applied_labels_log
  end

  test "apply_label_ids refuses protected prefix removals" do
    @client.listed_labels = [ { gmail_label_id: "Label_keep", name: "Keep/Offers-Contracts" } ]

    assert_raises(ArgumentError) do
      @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [], remove_ids: [ "Label_keep" ])
    end
  end

  test "label create update and delete are refused" do
    Carnelian::Notifications::NtfyService.sent_notifications = []
    assert_raises(ArgumentError) { @client.create_user_label(name: "CarnelianNew") }
    assert_raises(ArgumentError) { @client.update_user_label(id: "Label_8", name: "Renamed") }
    assert_raises(ArgumentError) { @client.delete_label_by_name!("Digests") }
    assert_empty @client.deleted_labels
    assert_equal 3, Carnelian::Notifications::NtfyService.sent_notifications.size
  end

  test "blocked modify alerts ntfy" do
    Carnelian::Notifications::NtfyService.sent_notifications = []
    assert_raises(ArgumentError) { @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [ "Label_missing" ], remove_ids: []) }
    assert_raises(ArgumentError) { @client.apply_labels(remote_id: "msg-p1-homelab-001", add_labels: [ "Digests" ]) }
    assert_raises(ArgumentError) { @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [], remove_ids: [ "Label_8" ]) }
    assert_equal 3, Carnelian::Notifications::NtfyService.sent_notifications.size
  end

  test "archive_inbox removes INBOX only when reason is user_archive" do
    @client.add_fixture(remote_id: "msg-archive-1", remote_labels: [ "INBOX", "UNREAD", "Label_8" ])

    @client.archive_inbox!(remote_id: "msg-archive-1")

    log = @client.applied_labels_log.last
    assert_equal [], log[:add_labels]
    assert_equal [ "INBOX" ], log[:remove_labels]
    labels = @client.fetch_full_message("msg-archive-1")[:remote_labels]
    assert_equal [ "UNREAD", "Label_8" ], labels
    assert_raises(ArgumentError) { @client.archive_inbox!(remote_id: "msg-archive-1", reason: "routing") }
    assert_raises(ArgumentError) { @client.apply_label_ids(remote_id: "msg-archive-1", add_ids: [], remove_ids: [ "INBOX" ]) }
  end

  test "gmail service wrapper logs every api call" do
    io = StringIO.new
    previous, Rails.logger = Rails.logger, ActiveSupport::Logger.new(io)
    inner = Object.new
    inner.define_singleton_method(:list_user_labels) { |*| [] }
    inner.define_singleton_method(:modify_message) { |*| true }
    service = Carnelian::Gmail::LabelWriteGuard::Service.new(inner, @account)
    service.list_user_labels("me")
    req = Struct.new(:add_label_ids, :remove_label_ids).new([ "Label_8" ], [])
    service.with_call_context(reason: "routing", provenance: [ "Label_3" ]) { service.modify_message("me", "msg-1", req) }
    logged = io.string.scan(/\{.*\}/).map { |line| JSON.parse(line) }
    payload = logged.last
    assert_equal 2, logged.size
    assert_equal %w[event method account_id remote_id add_label_ids remove_label_ids reason provenance], logged.first.keys
    assert_equal [ @account.id, "msg-1", [ "Label_8" ], "routing", [ "Label_3" ] ], payload.values_at("account_id", "remote_id", "add_label_ids", "reason", "provenance")
  ensure
    Rails.logger = previous
  end
end
