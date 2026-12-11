# frozen_string_literal: true

require "test_helper"

class DigestServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(
      name: "Digest",
      email: "digest@example.com",
      settings: EmailAccount::DEFAULT_SETTINGS.merge("digest_enabled" => true).to_json
    )
    @message = EmailMessage.create!(
      email_account: @account,
      remote_id: "digest-msg-1",
      sender: "news@example.com",
      subject: "Weekly digest fodder",
      received_at: 1.hour.ago,
      remote_labels_data: [ "UNREAD", "Briefing" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: @message,
      category: "newsletter",
      urgency: "P4",
      confidence: 0.95,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "briefing",
      left_inbox: true,
      applied_labels_data: [ "Briefing" ]
    )
  end

  test "generate collects deferred messages and creates delivery" do
    delivery = Carnelian::DigestService.new(@account).generate!

    assert_not_nil delivery
    assert_equal 1, delivery.item_count
    assert_includes delivery.item_ids_data, @message.id
    assert_equal "ready", delivery.status
  end

  test "generate skips when digest disabled" do
    @account.settings_data = @account.settings_data.merge("digest_enabled" => false)
    @account.save!

    assert_nil Carnelian::DigestService.new(@account.reload).generate!
  end

  test "generate does not create an empty delivery for muted promotions" do
    @message.triage_record.update!(category: "promotion", destination: "mute")

    assert_no_difference -> { @account.digest_deliveries.count } do
      assert_nil Carnelian::DigestService.new(@account).generate!
    end
  end

  test "generate_all creates digests for active accounts" do
    deliveries = Carnelian::DigestService.generate_all!
    assert deliveries.any? { |d| d.email_account_id == @account.id }
  end
end
