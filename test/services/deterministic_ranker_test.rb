# frozen_string_literal: true

require "test_helper"

class DeterministicRankerTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Ranker", email: "ranker@example.com")
  end

  test "list-unsubscribe routes to Digests" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-brief",
      sender: "list@example.com",
      subject: "Weekly update",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "briefing", decision.destination
    assert_equal "Digests", decision.category
    assert_includes decision.suggested_labels, "Digests"
    assert_not decision.action_required
  end

  test "spf-fail phishing heuristics route to suspect" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-phish",
      sender: "security@micros0ft-auth-verify.com",
      subject: "URGENT: Microsoft 365 Account Suspension",
      body_plain: "Please verify your credentials immediately",
      raw_headers_data: {
        "Received-SPF" => "fail",
        "Reply-To" => "evil@elsewhere.ru"
      }
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "suspect", decision.destination
    assert decision.needs_approval
  end

  test "trained sender overrides heuristics" do
    SenderRule.upsert_for!(@account, sender: "list@example.com", destination: "focus")
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-train",
      sender: "list@example.com",
      subject: "Weekly update",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "focus", decision.destination
  end

  test "unknown cold mail defaults to hold" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-hold",
      sender: "stranger@cold.example",
      subject: "Hello there"
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "hold", decision.destination
  end

  test "completed receipt is archived without becoming an action" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-receipt",
      sender: "billing@example.com",
      subject: "Paid receipt for invoice 123",
      body_plain: "Thank you for your payment. This invoice is paid in full."
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_nil decision.category
    assert_equal "hold", decision.destination
    assert_not decision.action_required
    assert_empty decision.suggested_labels
  end

  test "shipping exception stays in Focus while routine shipping is quiet" do
    routine = EmailMessage.create!(
      email_account: @account, remote_id: "r-ship-1", subject: "Your order shipped"
    )
    exception = EmailMessage.create!(
      email_account: @account, remote_id: "r-ship-2",
      subject: "Delivery exception: action required"
    )

    routine_decision = Carnelian::DeterministicRanker.new(routine).rank
    exception_decision = Carnelian::DeterministicRanker.new(exception).rank
    assert_equal "hold", routine_decision.destination
    assert_equal "focus", exception_decision.destination
    assert exception_decision.action_required
  end

  test "Gmail promotion category suppresses receipt-looking promotions" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-promo",
      subject: "Your free gift receipt",
      remote_labels_data: [ "CATEGORY_PROMOTIONS" ]
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_nil decision.category
    assert_equal "mute", decision.destination
  end

  test "Amazon order confirmations are receipts and tracking is shipping" do
    ordered = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-amz-ordered",
      sender: '"Amazon.com" <auto-confirm@amazon.com>',
      subject: "Ordered 1 item: Printers"
    )
    delivered = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-amz-delivered",
      sender: '"Amazon.com" <order-update@amazon.com>',
      subject: "Delivered 1 item: Printers",
      remote_labels_data: [ "CATEGORY_UPDATES" ]
    )
    shipped = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-amz-shipped",
      sender: '"Amazon.com" <shipment-tracking@amazon.com>',
      subject: "Shipped 1 item: Printers"
    )
    tracking_number = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-amz-track-num",
      sender: '"Amazon.com" <order-update@amazon.com>',
      subject: "Your package tracking number is ready",
      body_plain: "Track your package with this tracking number: 1Z999."
    )

    assert_nil Carnelian::DeterministicRanker.new(ordered).rank.category
    assert_nil Carnelian::DeterministicRanker.new(delivered).rank.category
    assert_nil Carnelian::DeterministicRanker.new(shipped).rank.category
    assert_nil Carnelian::DeterministicRanker.new(tracking_number).rank.category
    assert_equal "hold", Carnelian::DeterministicRanker.new(ordered).rank.destination
    assert_equal "hold", Carnelian::DeterministicRanker.new(shipped).rank.destination
  end

  test "email tracking links alone are not shipping" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-nylas-track",
      sender: "Vannaro Recruiter <vannaro@quanta.example>",
      subject: "Quanta | Building what comes next in finance | $19.7M Raised",
      body_plain: <<~BODY
        Hi Brian,

        We're a small team in SF and looking to hire senior engineers.

        Senior Product Engineer
        <https://tracking.us.nylas.com/l/abc123/0/deadbeef>

        Vannaro
        Quanta Recruiting Team
      BODY
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_not_equal "shipping", decision.category, decision.reasons.inspect
    assert_not_equal "receipt", decision.category, decision.reasons.inspect
  end

  test "job alert digests are suppressed as spam" do
    linkedin = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-job-alert",
      sender: "LinkedIn Job Alerts <jobalerts-noreply@linkedin.com>",
      subject: "Senior Software Engineer at Toast",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )
    indeed = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-indeed-alert",
      sender: "Indeed <donotreply@jobalert.indeed.com>",
      subject: "Forward Deployed Engineer (FDE) at Olive Systems. 5 more"
    )
    clera = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-clera-alert",
      sender: "Clera Jobs <jobs@mail.getclera.com>",
      subject: "1 new role for \"Forward Deployed Engineer, Data Engineer and Backend Engineer\"",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )
    builtin = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-builtin-alert",
      sender: "Built In <noreply@builtin.com>",
      subject: "New Software Engineering Job Matches",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )
    wellfound = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-wellfound-alert",
      sender: "Wellfound <team@hi.wellfound.com>",
      subject: "New jobs: Founding Software Engineer at RepoPlug and  4 more jobs",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )

    linkedin_decision = Carnelian::DeterministicRanker.new(linkedin).rank
    indeed_decision = Carnelian::DeterministicRanker.new(indeed).rank
    assert_equal "Digests", linkedin_decision.category
    assert_equal "briefing", linkedin_decision.destination
    assert_not linkedin_decision.action_required
    assert_equal "Digests", indeed_decision.category
    assert_equal "briefing", indeed_decision.destination

    [ clera, builtin, wellfound ].each do |msg|
      decision = Carnelian::DeterministicRanker.new(msg).rank
      assert_equal "Digests", decision.category, msg.sender
      assert_equal "briefing", decision.destination, msg.sender
      assert_not decision.action_required, msg.sender
      assert_includes decision.suggested_labels, "Digests", msg.sender
    end
  end

  test "file_job_applications holds ATS status mail under Applications" do
    @account.settings_data = @account.settings_data.merge("file_job_applications" => true)
    @account.save!

    greenhouse = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-ats-gh",
      sender: "Acme Careers <no-reply@acme.greenhouse.io>",
      subject: "Thanks for applying to Acme",
      body_plain: "We received your application for Forward Deployed Engineer."
    )
    generic = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-ats-generic",
      sender: "Careers <noreply@careers.example.com>",
      subject: "Your application status update",
      body_plain: "Update on your application for Staff Engineer."
    )

    greenhouse_decision = Carnelian::DeterministicRanker.new(greenhouse).rank
    assert_equal "hold", greenhouse_decision.destination
    assert_equal "Applications", greenhouse_decision.category
    assert_includes greenhouse_decision.suggested_labels, "Applications"
    assert_not greenhouse_decision.action_required

    generic_decision = Carnelian::DeterministicRanker.new(generic).rank
    assert_equal "Applications", generic_decision.category
    assert_equal "hold", generic_decision.destination
  end

  test "ATS platform senders file as application even when file_job_applications is off" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-ats-off",
      sender: "Acme Careers <no-reply@acme.greenhouse.io>",
      subject: "Thanks for applying to Acme",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "Applications", decision.category
    assert_equal "hold", decision.destination
  end

  test "generic noreply application copy still needs file_job_applications" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-ats-generic-off",
      sender: "Careers <noreply@careers.example.com>",
      subject: "Your application status update",
      body_plain: "Update on your application for Staff Engineer."
    )
    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_not_equal "application", decision.category
  end

  test "LinkedIn via-DM focuses even when linkedin_dms_only is off" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-li-dm-off",
      sender: '"Alex Recruiter (via LinkedIn)" <messages-noreply@linkedin.com>',
      subject: "Quick chat about a role?",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )
    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "focus", decision.destination
    assert_nil decision.category
    assert_empty decision.suggested_labels
  end

  test "linkedin_dms_only focuses via-LinkedIn DMs and mutes other LinkedIn mail" do
    settings = @account.settings_data.merge("linkedin_dms_only" => true)
    @account.settings_data = settings
    @account.save!

    dm = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-li-dm",
      sender: '"Sviatlana (via LinkedIn)" <messages-noreply@linkedin.com>',
      subject: "I still want to connect",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )
    noise = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-li-noise",
      sender: "LinkedIn <notifications-noreply@linkedin.com>",
      subject: "Your profile is popular - 65 search appearances",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )
    digest = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-li-digest",
      sender: "LinkedIn <messages-noreply@linkedin.com>",
      subject: "See hiring trends for Signify Technology",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )

    dm_decision = Carnelian::DeterministicRanker.new(dm).rank
    assert_equal "focus", dm_decision.destination
    assert_nil dm_decision.category
    assert_empty dm_decision.suggested_labels
    assert dm_decision.action_required

    assert_equal "mute", Carnelian::DeterministicRanker.new(noise).rank.destination
    assert_equal "mute", Carnelian::DeterministicRanker.new(digest).rank.destination
  end

  test "linkedin list mail stays briefing when linkedin_dms_only is off" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-li-brief",
      sender: "LinkedIn <notifications-noreply@linkedin.com>",
      subject: "Your profile is popular - 65 search appearances",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" }
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "briefing", decision.destination
  end

  test "Audible receipts file quietly while Audible deals stay suppressed" do
    order = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-aud-order",
      sender: "Audible <noreply@t.audible.com>",
      subject: "Thanks, your order is complete",
      remote_labels_data: [ "CATEGORY_UPDATES" ]
    )
    refund = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-aud-refund",
      sender: "Audible <noreply@t.audible.com>",
      subject: "Your refund confirmation",
      snippet: "Your refund for order number: D01-9593491-8925003 has been processed."
    )
    deal = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-aud-deal",
      sender: "Audible <noreply@mail.audible.com>",
      subject: "We think you'll like today's Daily Deal",
      remote_labels_data: [ "CATEGORY_PROMOTIONS" ]
    )

    assert_nil Carnelian::DeterministicRanker.new(order).rank.category
    assert_nil Carnelian::DeterministicRanker.new(refund).rank.category
    deal_decision = Carnelian::DeterministicRanker.new(deal).rank
    assert_nil deal_decision.category
    assert_equal "mute", deal_decision.destination
  end
  test "Indeed job alerts with receipt language stay Digests" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-indeed-receipt-words",
      sender: "Indeed <donotreply@jobalert.indeed.com>",
      subject: "Software Engineer at Example Co. 5 more",
      body_plain: "Your daily receipt of new roles. These jobs were delivered to your inbox."
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "Digests", decision.category
    assert_equal "briefing", decision.destination
    assert_not_equal "receipt", decision.category
    assert_not_equal "shipping", decision.category
  end

  test "Thanks for applying is Applications even with shipping language" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-ats-thanks-applying",
      sender: "Acme Careers <no-reply@acme.greenhouse.io>",
      subject: "Thanks for applying to Acme",
      body_plain: "We received your application. A confirmation receipt was delivered to this address."
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "Applications", decision.category
    assert_equal "hold", decision.destination
    assert_not_equal "receipt", decision.category
    assert_not_equal "shipping", decision.category
  end

  test "interview scheduling and CoderPad file as Interviews" do
    [
      [ "r-interview", "Scheduler <interview@acme.example>", "Please confirm your interview time", "Please confirm Tuesday 2pm PT" ],
      [ "r-coderpad", "CoderPad <no-reply@coderpad.io>", "Your take-home is ready", "Open the CoderPad session to begin." ]
    ].each do |remote_id, sender, subject, body|
      msg = EmailMessage.create!(email_account: @account, remote_id: remote_id, sender: sender, subject: subject, body_plain: body)
      decision = Carnelian::DeterministicRanker.new(msg).rank
      assert_equal "Interviews", decision.category, sender
      assert_includes decision.suggested_labels, "Interviews", sender
    end
  end

  test "Exponent mock-interview reminders are not Interviews" do
    msg = EmailMessage.create!(
      email_account: @account, remote_id: "r-exponent-mock",
      sender: "Exponent <reminders@tryexponent.com>",
      subject: "Mock interview reminder", body_plain: "Your practice interview starts in one hour."
    )
    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_not_equal "Interviews", decision.category
    refute_includes decision.suggested_labels, "Interviews"
  end

  test "Luma Meetup and Eventbrite mail files as Events" do
    [
      [ "r-luma", "Luma <hello@luma-mail.com>", "Reminder: community meetup tomorrow" ],
      [ "r-meetup", "Meetup <noreply@meetup.com>", "Tomorrow: Ruby meetup" ],
      [ "r-eventbrite", "Eventbrite <noreply@eventbrite.com>", "Your ticket for the community event" ]
    ].each do |remote_id, sender, subject|
      msg = EmailMessage.create!(email_account: @account, remote_id: remote_id, sender: sender, subject: subject)
      decision = Carnelian::DeterministicRanker.new(msg).rank
      assert_equal "Events", decision.category, sender
      assert_includes decision.suggested_labels, "Events", sender
    end
  end

  test "security notices hold as Security across providers" do
    [
      [ "r-google-sec", "Google <no-reply@accounts.google.com>", "Security alert", "A new sign-in on Windows Device" ],
      [ "r-signin", "Git Host <noreply@git.example>", "New sign-in detected", "A new sign-in to your account." ],
      [ "r-otp", "Bank <noreply@bank.example>", "Your verification code", "Your one-time code is 123456." ],
      [ "r-ssh", "Git Host <noreply@git.example>", "SSH key added", "A new SSH key was added to your account." ],
      [ "r-reset", "App <noreply@app.example>", "Reset your password", "Use this link to reset your password." ],
      [ "r-share", "Google <no-reply@accounts.google.com>", "Your Google Account data was shared", "A third-party app was granted account data access." ]
    ].each do |remote_id, sender, subject, body|
      msg = EmailMessage.create!(email_account: @account, remote_id: remote_id, sender: sender, subject: subject, body_plain: body)
      decision = Carnelian::DeterministicRanker.new(msg).rank
      assert_equal "hold", decision.destination, subject
      assert_equal "Security", decision.category, subject
      assert_includes decision.suggested_labels, "Security", subject
    end
  end

  test "Luma reminder with DKIM failure alone is not suspect" do
    msg = EmailMessage.create!(
      email_account: @account, remote_id: "r-luma-dkim",
      sender: "Luma <hello@luma-mail.com>", subject: "Reminder: community meetup tomorrow",
      body_plain: "See you at the event.",
      raw_headers_data: { "DKIM-Signature" => "verification failed", "Reply-To" => "host@elsewhere.example" }
    )
    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "Events", decision.category
    assert_not_equal "suspect", decision.destination
  end

  test "account sent mail is not routed to focus" do
    msg = EmailMessage.create!(
      email_account: @account, remote_id: "r-sent",
      sender: "Me <me@example.com>", subject: "Please review the contract today",
      body_plain: "Can you confirm by Friday?", remote_labels_data: [ "SENT" ]
    )
    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_not_equal "focus", decision.destination
    assert_equal "hold", decision.destination
  end

  test "bare CRITICAL body without ops sender is not Ops Focus" do
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "r-critical-noise",
      sender: "YC Digest <digest@ycombinator.example>",
      subject: "Startup news you might like",
      body_plain: "This CRITICAL hiring update is not an infra alert."
    )
    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_not_equal "ops", decision.category, decision.reasons.inspect
    assert_not_equal [ "focus", "ops" ], [ decision.destination, decision.category ]
  end

  test "PagerDuty and Alertmanager CRITICAL still route to Ops Focus" do
    pd = EmailMessage.create!(
      email_account: @account, remote_id: "r-pd",
      sender: "PagerDuty <noreply@pagerduty.com>",
      subject: "Triggered: api-prod high error rate",
      body_plain: "CRITICAL service degradation"
    )
    am = EmailMessage.create!(
      email_account: @account, remote_id: "r-am",
      sender: "Alertmanager <alertmanager@homelab.example>",
      subject: "disk full on lab-node",
      body_plain: "CrashLoopBackOff on jarvis"
    )
    [ pd, am ].each do |msg|
      decision = Carnelian::DeterministicRanker.new(msg).rank
      assert_equal "focus", decision.destination, msg.sender
      assert_nil decision.category, msg.sender
      assert_empty decision.suggested_labels, msg.sender
    end
  end

  test "sender training emits current categories or null" do
    SenderRule.upsert_for!(@account, sender: "list@example.com", destination: "briefing")
    briefing = EmailMessage.create!(
      email_account: @account, remote_id: "r-rule-brief",
      sender: "list@example.com", subject: "Weekly update"
    )
    SenderRule.upsert_for!(@account, sender: "vip@example.com", destination: "focus")
    focus = EmailMessage.create!(
      email_account: @account, remote_id: "r-rule-focus",
      sender: "vip@example.com", subject: "Hello"
    )

    briefing_decision = Carnelian::DeterministicRanker.new(briefing).rank
    assert_equal "Digests", briefing_decision.category
    assert_includes briefing_decision.suggested_labels, "Digests"

    focus_decision = Carnelian::DeterministicRanker.new(focus).rank
    assert_nil focus_decision.category
    assert_empty focus_decision.suggested_labels
  end

  test "sender rule target label sets category and suggested label" do
    SenderRule.upsert_for!(@account, sender: "meet@example.com", destination: "hold", target_label: "Events")
    msg = EmailMessage.create!(
      email_account: @account, remote_id: "r-rule-target",
      sender: "meet@example.com", subject: "See you there"
    )

    decision = Carnelian::DeterministicRanker.new(msg).rank
    assert_equal "hold", decision.destination
    assert_equal "Events", decision.category
    assert_includes decision.suggested_labels, "Events"
  end
end
