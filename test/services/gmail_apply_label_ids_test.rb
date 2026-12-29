# frozen_string_literal: true

require "test_helper"

class GmailApplyLabelIdsTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Apply Ids", email: "apply-ids@example.com")
    @client = @account.client
  end

  test "apply_label_ids adds an existing live label id" do
    confirmed = @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [ "Label_8" ], remove_ids: [])

    assert_includes confirmed, "Label_8"
    log = @client.applied_labels_log.last
    assert_equal [ "Label_8" ], log[:add_labels]
  end

  test "apply_label_ids refuses unknown ids and does not invent labels" do
    error = assert_raises(ArgumentError) do
      @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [ "Label_missing" ], remove_ids: [])
    end

    assert_match(/unknown Gmail label ids/, error.message)
    assert_empty @client.applied_labels_log
  end

  test "apply_label_ids refuses protected prefix removals" do
    @client.listed_labels = [ { gmail_label_id: "Label_keep", name: "Keep/Offers-Contracts" } ]

    assert_raises(ArgumentError) do
      @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [], remove_ids: [ "Label_keep" ], provenance_ids: [ "Label_keep" ])
    end
  end

  test "apply_label_ids refuses name-based writes" do
    error = assert_raises(ArgumentError) do
      @client.apply_labels(remote_id: "msg-p1-homelab-001", add_labels: [ "Digests" ], remove_labels: [])
    end

    assert_match(/name-based/, error.message)
  end

  test "apply_label_ids refuses removal without apply-time provenance" do
    @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [ "Label_8" ], remove_ids: [])

    error = assert_raises(ArgumentError) do
      @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [], remove_ids: [ "Label_8" ])
    end

    assert_match(/without apply-time provenance/, error.message)
    assert_includes @client.fetch_full_message("msg-p1-homelab-001")[:remote_labels], "Label_8"
  end

  test "apply_label_ids removes a label when provenance records Carnelian applied it" do
    @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [ "Label_8" ], remove_ids: [])
    confirmed = @client.apply_label_ids(
      remote_id: "msg-p1-homelab-001",
      add_ids: [],
      remove_ids: [ "Label_8" ],
      provenance_ids: [ "Label_8" ]
    )

    refute_includes confirmed, "Label_8"
  end

  test "label create update and delete are refused" do
    assert_raises(ArgumentError) { @client.create_user_label(name: "CarnelianNew") }
    assert_raises(ArgumentError) { @client.update_user_label(id: "Label_8", name: "Renamed") }
    assert_raises(ArgumentError) { @client.delete_label_by_name!("Digests") }
    assert_empty @client.deleted_labels
  end
end
