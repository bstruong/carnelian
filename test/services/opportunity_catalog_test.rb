# frozen_string_literal: true

require "test_helper"

class OpportunityCatalogTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Catalog Mail", email: "catalog_mail@example.com", active: true)
    @outreach = EmailMessage.create!(
      email_account: @account,
      remote_id: "cat-recruiter",
      thread_id: "thread-cat-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer role — quick chat?",
      body_plain: "I'm a technical recruiter with an open senior Rails role.",
      snippet: "Agency recruiter outreach",
      received_at: Time.utc(2026, 3, 15, 18, 0, 0)
    )
    EmailMessage.create!(
      email_account: @account,
      remote_id: "cat-noreply",
      sender: "Jobs <noreply@jobs.example>",
      subject: "12 new roles matching your alert",
      body_plain: "Unsubscribe · view in browser",
      snippet: "digest",
      received_at: Time.utc(2026, 3, 16, 12, 0, 0)
    )
    EmailMessage.create!(
      email_account: @account,
      remote_id: "cat-old",
      thread_id: "thread-cat-old",
      sender: "Sam Ortiz <sam@linq.com>",
      subject: "FDE role — would love to intro",
      body_plain: "I'm a recruiter hiring a forward-deployed engineer.",
      snippet: "Older outreach",
      received_at: Time.utc(2025, 6, 1, 12, 0, 0)
    )
    @catalog = Carnelian::OpportunityCatalog.from_accounts([ @account ], year: 2026)
  end

  test "default list is inbound outreach only from indexed 2026 messages" do
    assert_equal 1, @catalog.all.size
    row = @catalog.all.first

    assert_equal @outreach.id.to_s, row.id
    assert_equal "alex@clera.ai", row.from_email
    assert_equal "recruiter", row.kind
    assert_match(/Product Engineer/i, row.role)
    assert @catalog.all.none? { |r| r.from_email.match?(/noreply|mailer-daemon/i) }
  end

  test "year all includes prior-year outreach" do
    catalog = Carnelian::OpportunityCatalog.from_accounts([ @account ], year: nil)

    assert_equal 2, catalog.all.size
    assert_includes catalog.all.map(&:id), @outreach.id.to_s
  end

  test "stats count open confirm and auto-skipped rows" do
    stats = @catalog.stats

    assert_equal 1, stats[:open]
    assert_equal 0, stats[:needs_confirm] # high-signal recruiter
    assert_equal 1, stats[:auto_skipped]
    assert_equal 2026, stats[:year]
  end

  test "export payload uses outreach.candidate.v1 shape with real provider ids" do
    opportunity = @catalog.find(@outreach.id)
    payload = @catalog.export_payload(opportunity)

    assert_equal "outreach.candidate.v1", payload["contract_version"]
    assert_equal "Clera", payload.dig("opportunity", "company_name")
    assert_match(/Product Engineer/i, payload.dig("opportunity", "role_title"))
    assert_equal "recruiter", payload.dig("contact", "contact_kind")
    assert_equal "alex@clera.ai", payload.dig("contact", "email")
    assert_equal "thread-cat-recruiter", payload.dig("thread", "provider_thread_id")
    assert_includes payload.dig("evidence", "provider_message_ids"), "cat-recruiter"
    assert_equal 64, payload["idempotency_key"].length
  end

  test "default uses only active accounts" do
    inactive = EmailAccount.create!(name: "Inactive", email: "inactive_catalog@example.com", active: false)
    EmailMessage.create!(
      email_account: inactive,
      remote_id: "cat-inactive",
      sender: "Sam <sam@linq.com>",
      subject: "FDE role — would love to intro",
      body_plain: "I'm a recruiter hiring a forward-deployed engineer.",
      received_at: Time.utc(2026, 4, 1, 12, 0, 0)
    )

    catalog = Carnelian::OpportunityCatalog.default(year: 2026)
    refute_includes catalog.all.map(&:mailbox_email), inactive.email
  end

  test "snippet decodes Gmail HTML entities to plain text" do
    encoded = EmailMessage.create!(
      email_account: @account,
      remote_id: "cat-entities",
      thread_id: "thread-cat-entities",
      sender: "Jordan Lee <jordan@quanta.example>",
      subject: "Staff Engineer role at Quanta",
      body_plain: "Hi — It&#39;s a quick intro about the role.",
      snippet: "Hi — It&#39;s a quick intro about the role &amp; team.",
      received_at: Time.utc(2026, 6, 1, 12, 0, 0)
    )

    row = Carnelian::OpportunityCatalog.from_accounts([ @account ], year: 2026).find(encoded.id)

    assert_equal "Hi — It's a quick intro about the role & team.", row.snippet
    refute_match(/&#39;|&amp;/, row.snippet)
  end

  test "groups same Gmail thread into one row with newest headline" do
    follow_up = EmailMessage.create!(
      email_account: @account,
      remote_id: "cat-recruiter-2",
      thread_id: "thread-cat-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Re: Product Engineer role — quick chat?",
      body_plain: "Just bumping this — still hiring for the Product Engineer seat.",
      snippet: "Just bumping this",
      received_at: Time.utc(2026, 3, 20, 18, 0, 0)
    )

    catalog = Carnelian::OpportunityCatalog.from_accounts([ @account ], year: 2026)
    rows = catalog.all.select { |row| row.provider_thread_id == "thread-cat-recruiter" }

    assert_equal 1, rows.size
    row = rows.first
    assert_equal follow_up.id.to_s, row.id
    assert_equal follow_up.id, row.email_message_id
    assert_equal "Re: Product Engineer role — quick chat?", row.subject
    assert_equal 2, row.message_count
    assert_equal [ @outreach.id, follow_up.id ], row.email_message_ids
    assert_includes row.provider_message_ids, "cat-recruiter"
    assert_includes row.provider_message_ids, "cat-recruiter-2"
    assert_equal row, catalog.find(@outreach.id), "older message id still resolves the thread card"
    thread = catalog.thread_messages(row)
    assert_equal [ @outreach.id, follow_up.id ], thread.map(&:id)
    assert_operator thread.first.received_at, :<=, thread.last.received_at
  end
end
