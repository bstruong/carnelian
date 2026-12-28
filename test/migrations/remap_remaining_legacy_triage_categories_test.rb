# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261228210528_remap_remaining_legacy_triage_categories")

class RemapRemainingLegacyTriageCategoriesTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Mig2", email: "mig2@example.com")
  end

  test "nulls leftover legacy categories and strips legacy suggested labels" do
    receipt = create_record!("receipt", labels: %w[Hold Receipts])
    important = create_record!("important", labels: %w[Focus])
    promo = create_record!("promotion", destination: "hold", labels: %w[Money])
    current = create_record!("Security", labels: %w[Security])

    RemapRemainingLegacyTriageCategories.new.up

    assert_nil receipt.reload.category
    assert_equal [], receipt.suggested_labels_data
    assert_nil important.reload.category
    assert_equal [], important.suggested_labels_data
    promo.reload
    assert_nil promo.category
    assert_equal "mute", promo.destination
    assert_equal "Security", current.reload.category
    assert_equal [ "Security" ], current.suggested_labels_data
  end

  private

  def create_record!(category, destination: "hold", labels: [])
    message = EmailMessage.create!(
      email_account: @account, remote_id: "m-#{category}-#{SecureRandom.hex(2)}",
      sender: "x@example.com", subject: category
    )
    TriageRecord.create!(
      email_account: @account, email_message: message, category: category,
      urgency: "P4", confidence: 0.9, status: TriageRecord::STATUS_AUTO_LABELED,
      destination: destination, suggested_labels_data: labels, applied_labels_data: labels
    )
  end
end
