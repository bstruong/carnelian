# frozen_string_literal: true

require "test_helper"

class LeadExportTest < ActiveSupport::TestCase
  setup do
    Carnelian::Inference::Factory.reset_mock!
    Carnelian::FounderLeadCandidate.reset_seeds!
    @dir = Dir.mktmpdir("carnelian-lead-export")
    @account = EmailAccount.create!(
      name: "LeadExport",
      email: "lead_export@example.com",
      settings: EmailAccount::DEFAULT_SETTINGS.merge("deep_audit_model_preset" => "gemma4-27b").to_json
    )
  end

  teardown do
    Carnelian::FounderLeadCandidate.reset_seeds!
    FileUtils.remove_entry(@dir) if @dir && Dir.exist?(@dir)
  end

  test "year filter exports only that calendar year and writes snapshot" do
    in_2023 = EmailMessage.create!(
      email_account: @account,
      remote_id: "le-2023",
      sender: "Alex Founder <alex@startup.example>",
      subject: "Founder outreach — freelance help in SF",
      body_plain: "I'm the CEO/founder building in San Francisco and need hire help.",
      snippet: "Founder looking for freelance engineering",
      received_at: Time.utc(2023, 6, 15)
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: in_2023,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    EmailMessage.create!(
      email_account: @account,
      remote_id: "le-2024",
      sender: "Alex Founder <alex@startup.example>",
      subject: "Founder outreach — freelance help in SF",
      body_plain: "I'm the CEO/founder building in San Francisco and need hire help.",
      snippet: "Founder looking for freelance engineering",
      received_at: Time.utc(2024, 6, 15)
    )

    result = Carnelian::LeadExport.new(
      kind: :founder,
      accounts: [ @account ],
      year: 2023,
      artifact_dir: @dir
    ).run!

    assert_equal 1, result.accepted
    assert File.exist?(result.csv_path)
    assert File.exist?(result.snapshot_path)
    assert_equal File.join(@dir, "founder_leads_through_2023.csv"), result.snapshot_path

    jsonl = File.readlines(result.jsonl_path).map { |line| JSON.parse(line) }
    assert_equal [ "le-2023" ], jsonl.map { |row| row["message_id"] }
  end

  test "recruiter export accepts known recruiter" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "le-recruiter",
      sender: "Joe <joe@agency.example>",
      subject: "Role at Parafin",
      body_plain: "Curious if you'd consider a senior engineering role with us.",
      received_at: Time.utc(2023, 3, 1)
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::LeadExport.new(
      kind: :recruiter,
      accounts: [ @account ],
      year: 2023,
      artifact_dir: @dir
    ).run!

    assert_equal 1, result.accepted
    assert File.exist?(File.join(@dir, "recruiter_leads.csv"))
    assert File.exist?(File.join(@dir, "recruiter_leads_through_2023.csv"))
  end
end
