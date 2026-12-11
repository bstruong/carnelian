# frozen_string_literal: true

require "test_helper"

class OpportunitiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @account = EmailAccount.create!(name: "Opp Ctrl", email: "opp_ctrl@example.com", active: true)
    @outreach = EmailMessage.create!(
      email_account: @account,
      remote_id: "ctrl-recruiter",
      thread_id: "thread-ctrl-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer @ Clera — quick chat?",
      body_plain: "I'm a technical recruiter with an open Product Engineer role.",
      snippet: "Agency recruiter outreach",
      received_at: Time.utc(2026, 5, 10, 15, 0, 0)
    )
    EmailMessage.create!(
      email_account: @account,
      remote_id: "ctrl-noreply",
      sender: "JobBoard Alerts <noreply@jobboard.example>",
      subject: "12 new roles matching your alert",
      body_plain: "Unsubscribe",
      snippet: "digest",
      received_at: Time.utc(2026, 5, 11, 12, 0, 0)
    )
    @old = EmailMessage.create!(
      email_account: @account,
      remote_id: "ctrl-old",
      thread_id: "thread-ctrl-old",
      sender: "Sam Ortiz <sam@linq.com>",
      subject: "Forward Deployed Engineer role — intro?",
      body_plain: "I'm a technical recruiter hiring a Forward Deployed Engineer.",
      snippet: "Older recruiter outreach",
      received_at: Time.utc(2025, 2, 1, 12, 0, 0)
    )
  end

  test "index defaults to 2026 inbound outreach and never lists noreply automation" do
    get opportunities_path

    assert_response :success
    assert_select ".command-title", text: "Job opportunities"
    assert_select ".nav-item.active .nav-text", text: "Opportunities"
    assert_select ".opportunities-year-link.is-active", text: "2026"
    assert_select "td strong", text: "Clera"
    assert_select "td strong", text: "Linq", count: 0
    assert_select "td", text: /noreply/i, count: 0
    assert_select "td", text: /mailer-daemon/i, count: 0
    assert_select ".glance-label", text: /Auto-skipped/
  end

  test "all years includes prior-year outreach" do
    get opportunities_path(year: "all")

    assert_response :success
    assert_select ".opportunities-year-link.is-active", text: "All years"
    assert_select "td strong", text: "Clera"
    assert_select "td strong", text: "Linq"
  end

  test "show and confirm preview the Circles payload without exporting" do
    get opportunity_path(@outreach.id)
    assert_response :success
    assert_select ".command-title", text: /Clera/
    assert_select ".opportunity-detail-subject", text: /Product Engineer @ Clera/
    assert_select "a", text: "Confirm for Circles"
    assert_select ".analyze-chat-rail__title", text: "Analyze"
    assert_select ".opportunities-show-layout"
    assert_select ".opportunity-thread-message", count: 1
    assert_select ".opportunity-thread-message__body", text: /technical recruiter with an open Product Engineer role/

    get confirm_opportunity_path(@outreach.id)
    assert_response :success
    assert_select ".command-title", text: "Confirm → Circles Outreach"
    assert_select ".payload-preview", text: /outreach\.candidate\.v1/
    assert_select ".payload-preview", text: /alex@clera\.ai/
    assert_select ".payload-preview", text: /contact\.contact_kind/
    assert_select ".payload-preview", text: /idempotency_key/
    assert_select ".payload-preview", text: /inbound_new/
  end

  test "show renders every message in the Gmail thread oldest to newest" do
    earlier = EmailMessage.create!(
      email_account: @account,
      remote_id: "ctrl-recruiter-0",
      thread_id: "thread-ctrl-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer @ Clera — quick chat?",
      body_plain: "Opening note UNIQUE_THREAD_OPENER about the Product Engineer seat.",
      snippet: "Opening note",
      received_at: Time.utc(2026, 5, 9, 15, 0, 0)
    )
    follow_up = EmailMessage.create!(
      email_account: @account,
      remote_id: "ctrl-recruiter-2",
      thread_id: "thread-ctrl-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Re: Product Engineer @ Clera — quick chat?",
      body_plain: "Bumping UNIQUE_THREAD_BUMP for Product Engineer.",
      snippet: "Bumping",
      received_at: Time.utc(2026, 5, 12, 15, 0, 0)
    )

    get opportunity_path(follow_up.id)

    assert_response :success
    assert_select ".opportunity-detail-header .command-subtitle", text: /3 messages/
    assert_select ".opportunity-thread-panel .panel-title", text: /3 messages · oldest → newest/
    assert_select ".opportunity-thread-message", count: 3
    assert_select ".opportunity-thread-message__body", text: /UNIQUE_THREAD_OPENER/
    assert_select ".opportunity-thread-message__body", text: /technical recruiter with an open Product Engineer role/
    assert_select ".opportunity-thread-message__body", text: /UNIQUE_THREAD_BUMP/
    assert_select ".opportunity-thread-message.is-latest .opportunity-thread-message__body", text: /UNIQUE_THREAD_BUMP/
    assert_match(/UNIQUE_THREAD_OPENER.*technical recruiter.*UNIQUE_THREAD_BUMP/m, response.body)
    assert_equal earlier.thread_id, follow_up.thread_id
  end

  test "hidden automation ids are not reachable in the default queue" do
    get opportunity_path("noise-noreply-digest")
    assert_redirected_to opportunities_path(year: 2026)
  end

  test "export stub stays local and does not call Circles" do
    post export_opportunity_path(@outreach.id)
    assert_redirected_to opportunities_path(year: 2026)
    follow_redirect!
    assert_match(/Marked ready for Circles/, flash[:notice].to_s)
  end

  test "index empty state names the filtered year" do
    EmailMessage.delete_all

    get opportunities_path(year: 2026)

    assert_response :success
    assert_select "h2", text: "No 2026 inbound outreach yet"
  end

  test "index groups a Gmail thread into one row with message count" do
    follow_up = EmailMessage.create!(
      email_account: @account,
      remote_id: "ctrl-recruiter-2",
      thread_id: "thread-ctrl-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Re: Product Engineer @ Clera — quick chat?",
      body_plain: "Bumping the Product Engineer chat.",
      snippet: "Bumping",
      received_at: Time.utc(2026, 5, 12, 15, 0, 0)
    )

    get opportunities_path

    assert_response :success
    assert_select "td", text: /Re: Product Engineer @ Clera — quick chat\?/, count: 1
    assert_select ".muted-line", text: "2 messages"
    assert_select "a[href=?]", opportunity_path(follow_up.id, year: 2026)
    assert_select "td strong", text: "Clera", count: 1
  end

  test "show decodes HTML entities in thread body without XSS" do
    encoded = EmailMessage.create!(
      email_account: @account,
      remote_id: "ctrl-entities",
      thread_id: "thread-ctrl-entities",
      sender: "Jordan Lee <jordan@quanta.example>",
      subject: "Staff Engineer @ Quanta — intro?",
      body_plain: "Hi Brian, It&#39;s great to connect &amp; chat. &lt;script&gt;alert(1)&lt;/script&gt;",
      snippet: "Hi Brian, It&#39;s great to connect &amp; chat. &lt;script&gt;alert(1)&lt;/script&gt;",
      received_at: Time.utc(2026, 6, 2, 15, 0, 0)
    )

    get opportunity_path(encoded.id)

    assert_response :success
    # Decode then escape once: apostrophe/ampersand appear as single entities, not double-encoded.
    assert_match(/It&#39;s great to connect &amp; chat/, response.body)
    refute_match(/It&amp;#39;s/, response.body)
    refute_match(/&amp;amp;/, response.body)
    # Decoded tags must be re-escaped — never raw script markup.
    refute_match(/<script>alert\(1\)<\/script>/, response.body)
    assert_match(/&lt;script&gt;alert\(1\)&lt;\/script&gt;/, response.body)
  end

  test "index truncates long subjects with a title attribute for the full value" do
    long_subject = "Re: Forward Deployed Engineer opportunity with #{'VeryLongToken' * 8} at Clera — intro?"
    EmailMessage.create!(
      email_account: @account,
      remote_id: "ctrl-long-subject",
      thread_id: "thread-ctrl-long-subject",
      sender: "Alex Kim <alex@clera.ai>",
      subject: long_subject,
      body_plain: "I'm a technical recruiter with an open Forward Deployed Engineer role.",
      snippet: "Long subject outreach",
      received_at: Time.utc(2026, 5, 13, 15, 0, 0)
    )

    get opportunities_path

    assert_response :success
    assert_select ".opportunities-subject[title=?]", long_subject
    assert_select ".opportunities-subject", text: long_subject
  end
end
