# frozen_string_literal: true

require "test_helper"

class GmailLabelTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Label Inventory", email: "labels@example.com")
  end

  test "stores immutable gmail_label_id with current display name" do
    label = @account.gmail_labels.create!(gmail_label_id: "Label_8", name: "Digests")

    assert_equal "Label_8", label.gmail_label_id
    assert_equal "Digests", label.name
  end

  test "allows the same gmail_label_id on different accounts" do
    other = EmailAccount.create!(name: "Other Inbox", email: "other-labels@example.com")
    @account.gmail_labels.create!(gmail_label_id: "Label_8", name: "Digests")
    twin = other.gmail_labels.create!(gmail_label_id: "Label_8", name: "Digests")

    assert_equal "Label_8", twin.gmail_label_id
  end

  test "rejects duplicate gmail_label_id on the same account" do
    @account.gmail_labels.create!(gmail_label_id: "Label_8", name: "Digests")
    dup = @account.gmail_labels.build(gmail_label_id: "Label_8", name: "Renamed")

    assert_not dup.valid?
    assert_includes dup.errors[:gmail_label_id], "has already been taken"
  end

  test "requires gmail_label_id and name" do
    label = @account.gmail_labels.build

    assert_not label.valid?
    assert_includes label.errors[:gmail_label_id], "can't be blank"
    assert_includes label.errors[:name], "can't be blank"
  end
end
