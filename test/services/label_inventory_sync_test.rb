# frozen_string_literal: true

require "test_helper"

class LabelInventorySyncTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Inventory Sync", email: "inventory@example.com")
    @client = @account.client
  end

  test "sync stores user labels by immutable id and current name" do
    Carnelian::LabelInventorySync.new(@account).sync!

    digest = @account.gmail_labels.find_by!(gmail_label_id: "Label_8")
    assert_equal "Digests", digest.name
    assert_nil @account.gmail_labels.find_by(gmail_label_id: "INBOX")
  end

  test "rename keeps mapping on the same gmail_label_id" do
    Carnelian::LabelInventorySync.new(@account).sync!
    mapping = @account.category_label_mappings.find_by!(internal_category: "digests")
    mapping.update!(gmail_label_id: "Label_8")

    renamed = @client.list_labels.map { |row| row[:gmail_label_id] == "Label_8" ? row.merge(name: "Newsletters") : row }
    @client.listed_labels = renamed
    Carnelian::LabelInventorySync.new(@account).sync!

    assert_equal "Newsletters", @account.gmail_labels.find_by!(gmail_label_id: "Label_8").name
    assert_equal "Label_8", mapping.reload.gmail_label_id
  end

  test "deleted mapped label clears mapping to NULL and drops inventory row" do
    Carnelian::LabelInventorySync.new(@account).sync!
    mapping = @account.category_label_mappings.find_by!(internal_category: "digests")
    mapping.update!(gmail_label_id: "Label_8")

    @client.listed_labels = @client.list_labels.reject { |row| row[:gmail_label_id] == "Label_8" }
    Carnelian::LabelInventorySync.new(@account).sync!

    assert_nil mapping.reload.gmail_label_id
    assert_nil @account.gmail_labels.find_by(gmail_label_id: "Label_8")
  end

  test "account sync refreshes label inventory without creating labels" do
    assert_no_difference -> { @client.applied_labels_log.size } do
      Carnelian::SyncService.new(@account).sync!(limit: 1)
    end

    assert @account.gmail_labels.exists?(gmail_label_id: "Label_8")
    assert_equal 5, @account.category_label_mappings.count
  end
end
