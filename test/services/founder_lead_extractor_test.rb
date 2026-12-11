# frozen_string_literal: true

require "test_helper"

class FounderLeadExtractorTest < ActiveSupport::TestCase
  setup do
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(
      name: "Extractor",
      email: "leads_extractor@example.com",
      settings: EmailAccount::DEFAULT_SETTINGS.merge("deep_audit_model_preset" => "gemma4-27b").to_json
    )
  end

  test "accepts founder-shaped mail via mock Watchtower" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "fle-founder",
      sender: "Alex Founder <alex@startup.example>",
      subject: "Founder outreach — freelance help in SF",
      body_plain: "I'm the CEO/founder building in San Francisco and need hire help.",
      snippet: "Founder looking for freelance engineering",
      received_at: Time.current
    )
    candidate = Carnelian::FounderLeadCandidate::Result.new(
      email_message_id: msg.id,
      email_account_id: @account.id,
      sender: msg.sender,
      subject: msg.subject,
      received_at: msg.received_at,
      deterministic_score: 55,
      deterministic_reasons: [ "Founder/operator language" ],
      exclude_reason: nil,
      candidate?: true
    )

    result = Carnelian::FounderLeadExtractor.new(msg, candidate: candidate).extract!
    assert result.accepted?
    assert_equal "Founder", result.payload["title"]
    assert_operator result.payload["confidence"], :>, 0.5
    assert_nil result.reject_reason
  end

  test "rejects recruiter-shaped mail via mock Watchtower" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "fle-recruiter",
      sender: "Josh <josh@talent.example>",
      subject: "Role for a brand new business",
      body_plain: "I'm a technical recruiter / talent partner with an open role.",
      received_at: Time.current
    )

    result = Carnelian::FounderLeadExtractor.new(msg).extract!
    assert_not result.accepted?
    assert_match(/Recruiter/i, result.reject_reason)
  end
end
