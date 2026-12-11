# frozen_string_literal: true

require "test_helper"

class OpportunityIndexerTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Index Mail", email: "index_mail@example.com")
  end

  test "surfaces recruiter outreach and skips noreply automation" do
    outreach = EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer role — quick chat?",
      body_plain: "I'm a technical recruiter with an open senior Rails role.",
      snippet: "Agency recruiter outreach",
      received_at: Time.current
    )
    EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-noreply",
      sender: "Jobs <noreply@jobs.example>",
      subject: "12 new roles matching your alert",
      body_plain: "Unsubscribe · view in browser",
      snippet: "digest",
      received_at: Time.current
    )

    report = Carnelian::OpportunityIndexer.new([ @account ]).run.first

    assert_equal 2, report.scanned
    assert_equal 1, report.surfaced
    assert_equal 1, report.skipped
    assert_equal outreach.id, report.candidates.first.email_message_id
    assert_equal "recruiter", report.candidates.first.kind
    assert_operator report.skip_reasons["noreply_automation"], :>=, 1
  end

  test "summary aggregates both mailboxes" do
    other = EmailAccount.create!(name: "Index Mail 2", email: "index_mail_2@example.com")
    EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-a",
      sender: "noreply@example.com",
      subject: "ping"
    )
    EmailMessage.create!(
      email_account: other,
      remote_id: "idx-b",
      sender: "noreply@example.com",
      subject: "pong"
    )

    summary = Carnelian::OpportunityIndexer.new([ @account, other ]).summary

    assert_equal 2, summary[:accounts]
    assert_equal 2, summary[:scanned]
    assert_equal 0, summary[:surfaced]
    assert_equal 2, summary[:skipped]
  end

  test "year filter only scans messages received in that calendar year" do
    EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-2026",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer role — quick chat?",
      body_plain: "I'm a technical recruiter with an open senior Rails role.",
      received_at: Time.utc(2026, 4, 1, 12, 0, 0)
    )
    EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-2025",
      sender: "Sam Ortiz <sam@linq.com>",
      subject: "FDE role — would love to intro",
      body_plain: "I'm a recruiter hiring a forward-deployed engineer.",
      received_at: Time.utc(2025, 4, 1, 12, 0, 0)
    )

    report = Carnelian::OpportunityIndexer.new([ @account ], year: 2026).run.first

    assert_equal 1, report.scanned
    assert_equal 1, report.surfaced
  end

  test "Surfaces clear recruiters and skips therapy/family FPs" do
    josh = EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-josh",
      sender: "Josh Recruiter <josh@talent.example>",
      subject: "RE: Forward Deployed Engineer role for a brand new business unit",
      body_plain: "Would you be open to a quick chat about this Forward Deployed Engineer role?",
      snippet: "quick chat about Forward Deployed Engineer",
      received_at: Time.utc(2026, 11, 5, 17, 9, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    chelyn = EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-chelyn",
      sender: "Che Recruiter <che@search.example>",
      subject: "Confidential: Brian, an ex-Tesla hacker wants you on his SF team",
      body_plain: "Not your usual recruiter email. One of the founders led Tesla's hacking team.",
      snippet: "Not your usual recruiter email",
      received_at: Time.utc(2026, 11, 2, 19, 3, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    jon = EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-jon",
      sender: "Jon Recruiter <jon@careers.example>",
      subject: "Re: Engineering opportunity - global payments - $35M Series A",
      body_plain: "Following up on the engineering opportunity. $35M Series A for global payments.",
      snippet: "Following up on the engineering opportunity",
      received_at: Time.utc(2026, 11, 7, 15, 1, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL", "IMPORTANT" ]
    )
    EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-therapy",
      sender: "Ada Clinical <clinical@therapy.example>",
      subject: "Re: Referral: Michelle Vo",
      body_plain: "",
      snippet: "Yes, we can do your initial intake then start the DIVA 5. Ivy Pay text sent.",
      received_at: Time.utc(2026, 11, 3, 23, 56, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL", "IMPORTANT" ]
    )
    EmailMessage.create!(
      email_account: @account,
      remote_id: "idx-mom",
      sender: '"Relative, Sam" <relative@family.example>',
      subject: "job descriptions",
      body_plain: "",
      snippet: "",
      received_at: Time.utc(2026, 11, 5, 5, 3, 0),
      remote_labels_data: [ "CATEGORY_PERSONAL" ]
    )
    [ josh, chelyn, jon ].each do |msg|
      TriageRecord.create!(
        email_account: @account,
        email_message: msg,
        status: TriageRecord::STATUS_AUTO_LABELED,
        destination: "hold",
        category: "reference",
        queue_state: TriageRecord::QUEUE_OPEN
      )
    end

    report = Carnelian::OpportunityIndexer.new([ @account ], year: 2026).run.first
    surfaced_ids = report.candidates.map(&:email_message_id)
    kinds = report.candidates.map(&:kind)

    assert_equal 5, report.scanned
    assert_equal 3, report.surfaced
    assert_equal [ josh.id, chelyn.id, jon.id ].sort, surfaced_ids.sort
    assert kinds.all? { |kind| kind == "recruiter" }
    assert_operator report.skip_reasons["personal_not_opportunity"], :>=, 2
  end
end
