# frozen_string_literal: true

require "test_helper"

class LeadTechStackEnricherTest < ActiveSupport::TestCase
  setup do
    Carnelian::Inference::Factory.reset_mock!
    @dir = Dir.mktmpdir("carnelian-tech-stack")
    @account = EmailAccount.create!(
      name: "TechEnrich",
      email: "tech_enrich@example.com",
      settings: EmailAccount::DEFAULT_SETTINGS.to_json
    )
    @msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "enrich-1",
      sender: "Josh <josh@talent.example>",
      subject: "Role at Adaptalent",
      body_plain: "Need a Forward Deployed Engineer comfortable with Python and React.",
      received_at: Time.utc(2026, 1, 1)
    )
    File.write(
      File.join(@dir, "recruiter_leads.jsonl"),
      {
        message_id: @msg.remote_id,
        local_id: @msg.id,
        date: "2026-01-01",
        account: @account.email,
        recruiter_name: "Josh",
        recruiter_email: "josh@talent.example",
        recruiter_type: "Agency",
        company: "Adaptalent",
        role_title: "FDE",
        seniority: "Unknown",
        comp_signal: "",
        location: "SF Bay",
        tech_signals: "",
        confidence: 0.9,
        summary: "Outreach",
        deterministic_reasons: "",
        labels: "",
        message_id: @msg.remote_id
      }.to_json + "\n"
    )
  end

  teardown do
    FileUtils.remove_entry(@dir) if @dir && Dir.exist?(@dir)
  end

  test "backfills tech_stack onto recruiter artifact" do
    result = Carnelian::LeadTechStackEnricher.new(
      kind: :recruiter,
      artifact_dir: @dir,
      use_llm: false
    ).run!

    assert_equal 1, result.updated
    row = JSON.parse(File.read(File.join(@dir, "recruiter_leads.jsonl")).lines.first)
    assert_includes row["tech_stack"], "Python"
    assert_includes row["tech_stack"], "React"
    assert File.exist?(File.join(@dir, "recruiter_leads.csv"))
  end

  test "defaults omitted model to the shared 12b preset" do
    enricher = Carnelian::LeadTechStackEnricher.new(kind: :recruiter, artifact_dir: @dir)
    assert_equal Carnelian::DEFAULT_MODEL_PRESET, enricher.model
    assert_equal "gemma4-12b", enricher.model
  end
end
