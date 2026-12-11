# frozen_string_literal: true

require "test_helper"

class RecruiterLeadCandidateTest < ActiveSupport::TestCase
  setup do
    Carnelian::FounderLeadCandidate.reset_seeds!
    @account = EmailAccount.create!(name: "RecruiterLeads", email: "recruiter_candidate@example.com")
  end

  teardown do
    Carnelian::FounderLeadCandidate.reset_seeds!
  end

  test "accepts known recruiter email" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rlc-joe",
      sender: "Joe <joe@agency.example>",
      subject: "Role at Parafin",
      body_plain: "Curious if you'd consider a senior engineering role with us.",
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

    result = Carnelian::RecruiterLeadCandidate.evaluate(msg)
    assert result.candidate?, result.exclude_reason
    assert_includes result.deterministic_reasons, "Known recruiter address"
  end

  test "rejects Clera Built In and Wellfound alert digests" do
    [
      [ "rlc-clera-alert", "Clera Jobs <jobs@mail.getclera.com>", "2 new roles for \"Backend Engineer\"" ],
      [ "rlc-builtin-alert", "Built In <noreply@builtin.com>", "New Software Engineering Job Matches" ],
      [ "rlc-wellfound-alert", "Wellfound <team@hi.wellfound.com>", "New jobs: Founding Software Engineer at RepoPlug and  4 more jobs" ]
    ].each do |remote_id, sender, subject|
      msg = EmailMessage.create!(
        email_account: @account,
        remote_id: remote_id,
        sender: sender,
        subject: subject,
        body_plain: "Digest body",
        received_at: Time.utc(2026, 12, 4, 12, 0, 0),
        remote_labels_data: [ "CATEGORY_UPDATES" ]
      )
      result = Carnelian::RecruiterLeadCandidate.evaluate(msg)
      assert_not result.candidate?, "#{sender}: #{result.exclude_reason}"
      assert_match(/Job (alert|board)|non-opportunity/i, result.exclude_reason)
    end
  end

  test "rejects job alert digests" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rlc-digest",
      sender: "LinkedIn Job Alerts <jobalerts-noreply@linkedin.com>",
      subject: "12 new jobs for Software Engineer",
      body_plain: "Recommended jobs for you this week.",
      received_at: Time.current
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "mute",
      category: "newsletter",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::RecruiterLeadCandidate.evaluate(msg)
    assert_not result.candidate?
    assert_match(/Job alert|digest|LinkedIn noise|Muted/i, result.exclude_reason)
  end

  test "rejects accepted founder seeds" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rlc-founder-seed",
      sender: "Bianca Founder <bianca@startup.example>",
      subject: "coffee?",
      body_plain: "Would love a quick chat next week.",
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

    result = Carnelian::RecruiterLeadCandidate.evaluate(msg)
    assert_not result.candidate?
    assert_match(/founder seed/i, result.exclude_reason)
  end

  test "accepts example recruiter patterns" do
    fixtures = [
      {
        remote_id: "rlc-josh",
        sender: "Josh Recruiter <josh@talent.example>",
        subject: "RE: Forward Deployed Engineer role for a brand new business unit | Manufacturing AI + Robotics - Torrance or Bay area",
        body_plain: "Hi Brian,\n\nWould you be open to having a quick chat or seeing a full job description? If this feels like a fit, I can get you on a call this week.\n\nJosh Recruiter\nAdapt Talent",
        reason: "Known recruiter"
      },
      {
        remote_id: "rlc-chelyn",
        sender: "Che Recruiter <che@search.example>",
        subject: "Confidential: Brian, an ex-Tesla hacker wants you on his SF team",
        body_plain: "Hi Brian\n\nNot your usual recruiter email, I promise. For six years, one of the founders led Tesla's in-house hacking team.",
        reason: "Known recruiter|Agency"
      },
      {
        remote_id: "rlc-jon",
        sender: "Jon Recruiter <jon@careers.example>",
        subject: "Re: Engineering opportunity - global payments - $35M Series A",
        body_plain: "Hey Brian,\n\nFollowing up on the engineering opportunity. A few things that stand out:\n- $35M Series A led by Oak HC/FT\n- Build infrastructure that makes global payments faster",
        reason: "Known recruiter|Agency|Personalized"
      }
    ]

    fixtures.each do |fixture|
      msg = EmailMessage.create!(
        email_account: @account,
        remote_id: fixture[:remote_id],
        sender: fixture[:sender],
        subject: fixture[:subject],
        body_plain: fixture[:body_plain],
        snippet: fixture[:body_plain].truncate(160),
        received_at: Time.utc(2026, 11, 5, 12, 0, 0),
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

      result = Carnelian::RecruiterLeadCandidate.evaluate(msg)
      assert result.candidate?, "#{fixture[:remote_id]}: #{result.exclude_reason}"
      assert_operator result.deterministic_score, :>=, Carnelian::RecruiterLeadCandidate::MIN_SCORE
      assert(
        result.deterministic_reasons.any? { |r| r.match?(/#{fixture[:reason]}/i) },
        "#{fixture[:remote_id]} reasons=#{result.deterministic_reasons.inspect}"
      )
    end
  end

  test "rejects clinical and family non-opportunity senders" do
    therapy = EmailMessage.create!(
      email_account: @account,
      remote_id: "rlc-therapy",
      sender: "Ada Clinical <clinical@therapy.example>",
      subject: "Re: Referral: Michelle Vo",
      body_plain: "",
      snippet: "Hi Brian, That's great, I'm looking forward to working with you! Yes, we can do your initial intake before the end of the month, then start the DIVA 5.",
      received_at: Time.utc(2026, 11, 3, 12, 0, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL", "IMPORTANT" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: therapy,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    family = EmailMessage.create!(
      email_account: @account,
      remote_id: "rlc-mom",
      sender: '"Relative, Sam" <relative@family.example>',
      subject: "job descriptions",
      body_plain: "",
      snippet: "",
      received_at: Time.utc(2026, 11, 4, 12, 0, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: family,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "reference",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    therapy_result = Carnelian::RecruiterLeadCandidate.evaluate(therapy)
    assert_not therapy_result.candidate?
    assert_match(/non-opportunity|Therapy|clinical/i, therapy_result.exclude_reason)

    family_result = Carnelian::RecruiterLeadCandidate.evaluate(family)
    assert_not family_result.candidate?
    assert_match(/non-opportunity|No personalized/i, family_result.exclude_reason)
  end

  test "surfaces Quanta recruiting even when triage mislabeled shipping" do
    Carnelian::OpportunitySenders.reset!

    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "rlc-quanta",
      sender: "Vannaro Recruiter <vannaro@quanta.example>",
      subject: "Quanta | Building what comes next in finance | $19.7M Raised",
      body_plain: <<~BODY,
        Hi Brian,

        We're a small team in SF and looking to hire senior and staff engineers
        who like sitting close to users. Would you be open to a chat?

        Senior Product Engineer
        <https://tracking.us.nylas.com/l/bcd7fce0/0/deadbeef>

        Vannaro
        Quanta Recruiting Team
      BODY
      snippet: "We're a small team in SF and looking to hire senior and staff engineers",
      received_at: Time.utc(2026, 11, 19, 17, 39, 22),
      remote_labels_data: [ "IMPORTANT", "CATEGORY_PERSONAL", "Hold", "Shipping" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: msg,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      category: "shipping",
      queue_state: TriageRecord::QUEUE_OPEN
    )

    result = Carnelian::RecruiterLeadCandidate.evaluate(msg)
    assert result.candidate?, result.exclude_reason
    assert_operator result.deterministic_score, :>=, Carnelian::RecruiterLeadCandidate::MIN_SCORE
    assert(
      result.deterministic_reasons.any? { |r| r.match?(/Known recruiter|Agency|Recruit|Personalized|hiring/i) },
      result.deterministic_reasons.inspect
    )
  end
end
