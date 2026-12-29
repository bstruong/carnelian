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

  test "apply_label_ids skips unknown ids and does not invent labels" do
    confirmed = @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [ "Label_missing" ], remove_ids: [])

    assert_not_includes confirmed, "Label_missing"
    assert_empty @client.applied_labels_log
  end

  test "apply_label_ids does not remove unmapped Recruiters or Label_2" do
    Carnelian::LabelInventorySync.new(@account).sync!
    @account.client.label_name_by_id = @account.client.label_name_by_id.merge("Label_2" => "UnmappedTwo")
    confirmed = @account.client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [], remove_ids: [ "Label_1", "Label_2" ])

    assert_empty confirmed
    assert_empty @account.client.applied_labels_log
  end

  test "apply_label_ids refuses protected prefix removals" do
    @client.listed_labels = [ { gmail_label_id: "Label_keep", name: "Keep/Offers-Contracts" } ]

    assert_raises(ArgumentError) do
      @client.apply_label_ids(remote_id: "msg-p1-homelab-001", add_ids: [], remove_ids: [ "Label_keep" ])
    end
  end
end
