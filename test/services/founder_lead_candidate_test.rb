# frozen_string_literal: true

require "test_helper"

class FounderLeadCandidateTest < ActiveSupport::TestCase
  setup do
    Carnelian::FounderLeadCandidate.reset_seeds!
    @account = EmailAccount.create!(name: "Leads", email: "leads_candidate@example.com")
  end

  teardown do
    Carnelian::FounderLeadCandidate.reset_seeds!
  end

  test "accepts founder outreach with person-shaped sender" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-founder",
      sender: "Alex Chen <alex@stealthstartup.com>",
      subject: "Freelance help for our SF seed-stage product",
      body_plain: "I'm the founder of a YC company in San Francisco building a new product. Looking for freelance engineering help.",
      received_at: Time.current
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert result.candidate?
    assert_nil result.exclude_reason
    assert_operator result.deterministic_score, :>=, Carnelian::FounderLeadCandidate::MIN_SCORE
    assert_includes result.deterministic_reasons.join(" "), "Founder"
  end

  test "seeded accepted domain includes follow-up without founder keyword" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-seed-followup",
      sender: "Bianca Founder <bianca@startup.example>",
      subject: "Re: Where AI meets real engineering execution",
      body_plain: "Following up on my last note — free later this week?",
      received_at: Time.current
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert result.candidate?, result.exclude_reason
    assert_includes result.deterministic_reasons, "Previously accepted founder seed"
  end

  test "soft coffee chat from company domain is a candidate" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-coffee",
      sender: "Alex Founder <alex@startup.example>",
      subject: "coffee?",
      body_plain: "Would love a quick chat next week if you're free.",
      received_at: Time.current,
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert result.candidate?, result.exclude_reason
    assert(
      result.deterministic_reasons.any? { |r| r.match?(/Soft operator|Personal mail|company domain/i) },
      result.deterministic_reasons.inspect
    )
  end

  test "rejects recruiter agency outreach" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-recruiter",
      sender: "Josh <josh@talent.example>",
      subject: "RE: Forward Deployed Engineer role",
      body_plain: "I'm a technical recruiter reaching out about an open role and comp range.",
      received_at: Time.current
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert_not result.candidate?
    assert_match(/Recruiter/i, result.exclude_reason)
  end

  test "rejects intuitotalent and founding engineer hiring posts" do
    agency = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-intuito",
      sender: "Justice Dixon <justice.dixon@intuito.example>",
      subject: "Founding engineer role at PearVC-backed company",
      body_plain: "Exciting founding engineer role, $150k–$200k.",
      received_at: Time.current,
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: agency,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    posting = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-founding-role",
      sender: "Ops <hello@resonate.example>",
      subject: "Founding Engineer #1 @ Resonate AI",
      body_plain: "Founding Full-Stack role at $180k for our team.",
      received_at: Time.current,
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: posting,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    agency_result = Carnelian::FounderLeadCandidate.evaluate(agency)
    assert_not agency_result.candidate?
    assert_match(/Recruiter|Hiring/i, agency_result.exclude_reason)

    posting_result = Carnelian::FounderLeadCandidate.evaluate(posting)
    assert_not posting_result.candidate?
    assert_match(/Recruiter|Hiring/i, posting_result.exclude_reason)
  end

  test "rejects known recruiter joe@agency.example even on company domain" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-agency-recruiter",
      sender: "Joe Recruiter <joe@agency.example>",
      subject: "Brian, Help Build the Future of Embedded Finance",
      body_plain: "Would love to reconnect about roles on our eng team.",
      received_at: Time.current,
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert_not result.candidate?
    assert_match(/Recruiter/i, result.exclude_reason)
  end

  test "rejects rabbitsign transactional mail" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-rabbit",
      sender: "Ada Clinical via RabbitSign <admin@rabbitsign.com>",
      subject: "All parties have signed",
      body_plain: "Document signed.",
      received_at: Time.current
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "focus",
      category: "important",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert_not result.candidate?
    assert_match(/Transactional|Recruiter|No-reply|system/i, result.exclude_reason)
  end

  test "rejects muted job alert digests" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-job-alert",
      sender: "LinkedIn Job Alerts <jobalerts-noreply@linkedin.com>",
      subject: "Salesforce is hiring: Forward Deployed Engineer",
      received_at: Time.current
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "mute",
      category: "promotion",
      queue_state: TriageRecord::QUEUE_DONE
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert_not result.candidate?
  end

  test "accepts LinkedIn DM even from messages-noreply" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-li-dm",
      sender: '"Alex (via LinkedIn)" <messages-noreply@linkedin.com>',
      subject: "I still want to connect",
      body_plain: "Would love to chat about what we're building at our startup.",
      received_at: Time.current
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "focus",
      category: "actionable",
      suggested_labels: [ "Focus", "People" ].to_json,
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert result.candidate?, result.exclude_reason
    assert_includes result.deterministic_reasons, "LinkedIn direct message"
  end

  test "rejects synthetic clinical intake sender" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-therapy",
      sender: "Ada Clinical <clinical@therapy.example>",
      subject: "Re: Referral: Michelle Vo",
      body_plain: "",
      snippet: "Hi Brian, Great, thanks for completing all the documents! I have just sent the Ivy Pay text. Looking forward to your initial intake.",
      received_at: Time.utc(2026, 11, 3, 15, 56, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL", "IMPORTANT" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert_not result.candidate?
    assert_match(/non-opportunity|Therapy|clinical/i, result.exclude_reason)
  end

  test "rejects empty job-descriptions family mail from company domain" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-mom-jobs",
      sender: '"Relative, Sam" <relative@family.example>',
      subject: "job descriptions",
      body_plain: "",
      snippet: "",
      received_at: Time.utc(2026, 11, 4, 21, 3, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert_not result.candidate?
    assert_match(/non-opportunity|No founder/i, result.exclude_reason)
  end

  test "rejects therapy language even from unknown clinical sender" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "flc-clinical-lang",
      sender: "Clinic Admin <admin@baytherapy.example>",
      subject: "Intake paperwork",
      body_plain: "Please complete the informed consent form and intake form before your first therapy session.",
      snippet: "informed consent and intake form",
      received_at: Time.current,
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::FounderLeadCandidate.evaluate(msg)
    assert_not result.candidate?
    assert_match(/Therapy|clinical/i, result.exclude_reason)
  end
end
