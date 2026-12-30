# frozen_string_literal: true

require "test_helper"

class TechStackExtractorTest < ActiveSupport::TestCase
  setup do
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(
      name: "TechStack",
      email: "tech_stack@example.com",
      settings: EmailAccount::DEFAULT_SETTINGS.to_json
    )
  end

  test "deterministic scan finds concrete stack tokens" do
    found = Carnelian::TechStackExtractor.scan_text(
      "We need a Rails + TypeScript engineer; Postgres and AWS a plus."
    )
    assert_includes found, "Rails"
    assert_includes found, "TypeScript"
    assert_includes found, "PostgreSQL"
    assert_includes found, "AWS"
  end

  test "extract merges body scan with mock Watchtower" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "tsx-1",
      sender: "Jordan <jordan@agency.example>",
      subject: "Senior role — Rails + TypeScript",
      body_plain: "Looking for someone strong in Rails and TypeScript for our product.",
      received_at: Time.current
    )

    result = Carnelian::TechStackExtractor.new(msg).extract!
    assert_includes result.tech_stack, "Rails"
    assert_includes result.tech_stack, "TypeScript"
  end

  test "merge_signals drops vague fullstack labels" do
    merged = Carnelian::TechStackExtractor.merge_signals("Fullstack", "Rails, unknown", "TypeScript", "AI")
    assert_equal "Rails, TypeScript", merged
  end

  test "falls back to the shared 12b preset when account model_preset is blank" do
    @account.update!(settings: @account.settings_data.merge("model_preset" => "").to_json)
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "tsx-blank-preset",
      sender: "Jordan <jordan@agency.example>",
      subject: "Role",
      body_plain: "Rails role",
      received_at: Time.current
    )

    extractor = Carnelian::TechStackExtractor.new(msg)
    assert_equal Carnelian::DEFAULT_MODEL_PRESET, extractor.model
    assert_equal "gemma4-12b", extractor.model
  end
end
