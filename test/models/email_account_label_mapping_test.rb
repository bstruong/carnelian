# frozen_string_literal: true

require "test_helper"

class EmailAccountLabelMappingTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Map Config", email: "map-config@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
  end

  test "map_category_label sets and clears a mapping by label id" do
    mapping = @account.map_category_label!("Digests", "Label_8")
    assert_equal "Label_8", mapping.gmail_label_id

    cleared = @account.map_category_label!("digests", nil)
    assert_nil cleared.gmail_label_id
  end

  test "suggested_category_labels proposes inventory ids without writing mappings" do
    suggestions = @account.suggested_category_labels

    assert_equal "Label_8", suggestions["digests"]
    assert_nil @account.category_label_mappings.find_by!(internal_category: "digests").gmail_label_id
  end

  test "per-account protected prefixes cover configured trees" do
    @account.update!(settings_data: @account.settings_data.merge("protected_label_prefixes" => [ "Keep", "Employers" ]))

    assert @account.protected_label_name?("Keep/Offers-Contracts")
    assert @account.protected_label_name?("Employers/Acme")
    assert_not @account.protected_label_name?("Digests")
  end
end
