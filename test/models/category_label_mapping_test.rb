# frozen_string_literal: true

require "test_helper"

class CategoryLabelMappingTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Mapping Account", email: "mapping@example.com")
  end

  test "new accounts default every internal category mapping to NULL" do
    mappings = @account.category_label_mappings.order(:internal_category)

    assert_equal Carnelian::InternalCategories::ALL.sort, mappings.map(&:internal_category)
    assert mappings.all? { |mapping| mapping.gmail_label_id.nil? }
    assert mappings.none?(&:mapped?)
  end

  test "rejects recruiters as an internal category" do
    mapping = @account.category_label_mappings.build(internal_category: "recruiters")

    assert_not mapping.valid?
    assert_includes mapping.errors[:internal_category], "is not included in the list"
  end

  test "maps a category only to a synced gmail_label_id on the same account" do
    @account.gmail_labels.create!(gmail_label_id: "Label_8", name: "Newsletters")
    mapping = @account.category_label_mappings.find_by!(internal_category: "digests")

    mapping.update!(gmail_label_id: "Label_8")

    assert mapping.mapped?
    assert_equal "Label_8", mapping.reload.gmail_label_id
  end

  test "rejects a gmail_label_id that is not in this account inventory" do
    mapping = @account.category_label_mappings.find_by!(internal_category: "digests")
    mapping.gmail_label_id = "Label_missing"

    assert_not mapping.valid?
    assert_includes mapping.errors[:gmail_label_id], "must match a synced Gmail label on this account"
  end

  test "normalizes stored triage category names onto internal keys" do
    assert_equal "interviews", Carnelian::InternalCategories.normalize("Interviews")
    assert_equal "digests", Carnelian::InternalCategories.normalize("Digests")
    assert_nil Carnelian::InternalCategories.normalize("Recruiters")
    assert_equal %w[interviews applications digests events security], Carnelian::InternalCategories::ALL
  end
end
