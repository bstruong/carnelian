# frozen_string_literal: true

require "test_helper"

class DigestsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Digest Ctrl", email: "digest_ctrl@example.com")
    @message = EmailMessage.create!(
      email_account: @account,
      remote_id: "dctl-1",
      sender: "news@example.com",
      subject: "Deferred item",
      received_at: Time.current,
      remote_labels_data: [ "UNREAD", "Briefing" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: @message,
      category: "newsletter",
      urgency: "P4",
      confidence: 0.9,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "briefing",
      left_inbox: true,
      applied_labels_data: [ "Briefing" ]
    )
    @digest = Carnelian::DigestService.new(@account).generate!
  end

  test "index and show render" do
    get digests_path
    assert_response :success
    assert_select ".command-title", text: "Today"
    assert_select ".today-section", minimum: 1

    get digest_path(@digest)
    assert_response :success
    assert_match(/Deferred item/, response.body)
  end

  test "restore trains sender back to focus without mutating INBOX or UNREAD" do
    post restore_digest_path(@digest), params: { email_message_id: @message.id, train: true }
    assert_redirected_to digest_path(@digest)

    rule = SenderRule.find_by(pattern: "news@example.com")
    assert_equal "focus", rule.destination
    labels = @message.reload.remote_labels_data
    assert_includes labels, "UNREAD"
    assert_empty(@account.client.applied_labels_log.flat_map { |l| l[:remove_labels] } & %w[INBOX UNREAD])
  end

  test "mark_read no longer clears UNREAD" do
    post mark_read_digest_path(@digest), params: { email_message_id: @message.id }
    assert_redirected_to digest_path(@digest)
    assert_includes @message.reload.remote_labels_data, "UNREAD"
    assert_empty(@account.client.applied_labels_log.flat_map { |l| l[:remove_labels] } & %w[INBOX UNREAD])
  end
end
