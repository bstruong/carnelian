# frozen_string_literal: true

require "test_helper"

class RecruiterLeadExtractorTest < ActiveSupport::TestCase
  setup do
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(
      name: "RecruiterExtractor",
      email: "recruiter_extractor@example.com",
      settings: EmailAccount::DEFAULT_SETTINGS.merge("deep_audit_model_preset" => "gemma4-27b").to_json
    )
  end

  test "accepts personalized recruiter outreach via mock Watchtower" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rle-agency",
      sender: "Jordan <jordan@agency.example>",
      subject: "Senior Software Engineer role",
      body_plain: "I'm a technical recruiter with an open senior Rails role.",
      snippet: "Agency recruiter outreach",
      received_at: Time.current
    )

    result = Carnelian::RecruiterLeadExtractor.new(msg).extract!
    assert result.accepted?
    assert_equal "Agency", result.payload["recruiter_type"]
    assert_operator result.payload["confidence"], :>, 0.5
  end

  test "rejects job-alert digests via mock Watchtower" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rle-digest",
      sender: "LinkedIn Job Alerts <jobalerts-noreply@linkedin.com>",
      subject: "Recommended jobs digest",
      body_plain: "Job alerts digest: 12 new recommended jobs.",
      received_at: Time.current
    )

    result = Carnelian::RecruiterLeadExtractor.new(msg).extract!
    assert_not result.accepted?
    assert_match(/Job alert|digest/i, result.reject_reason)
  end
end
