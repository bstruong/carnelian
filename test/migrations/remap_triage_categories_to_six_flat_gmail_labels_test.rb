# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261213051828_remap_triage_categories_to_six_flat_gmail_labels")

class RemapTriageCategoriesToSixFlatGmailLabelsTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Mig", email: "mig@example.com")
  end

  test "remaps flat categories and nulls legacy uncategorized" do
    dig = create_record!("newsletter")
    app = create_record!("application")
    sec = create_record!("phishing_threat")
    ops = create_record!("ops")
    promo = create_record!("promotion", destination: "hold")

    RemapTriageCategoriesToSixFlatGmailLabels.new.up

    assert_equal "Digests", dig.reload.category
    assert_equal "Applications", app.reload.category
    assert_equal "Security", sec.reload.category
    assert_nil ops.reload.category
    promo.reload
    assert_nil promo.category
    assert_equal "mute", promo.destination
  end

  private

  def create_record!(category, destination: "hold")
    message = EmailMessage.create!(
      email_account: @account, remote_id: "m-#{category}-#{SecureRandom.hex(2)}",
      sender: "x@example.com", subject: category
    )
    TriageRecord.create!(
      email_account: @account, email_message: message, category: category,
      urgency: "P4", confidence: 0.9, status: TriageRecord::STATUS_AUTO_LABELED,
      destination: destination
    )
  end
end
