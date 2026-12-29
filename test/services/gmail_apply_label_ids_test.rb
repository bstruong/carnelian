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
    assert_equal "Carnelian blocked a Gmail label write", Carnelian::Notifications::NtfyService.sent_notifications.first[:title]
  end
end
