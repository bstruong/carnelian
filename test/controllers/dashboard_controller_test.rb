# frozen_string_literal: true

require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  setup do
    @account = EmailAccount.create!(name: "Dash Test", email: "dash_test@example.com")
    @msg = EmailMessage.create!(email_account: @account, remote_id: "m-dash-1", subject: "Dashboard Test")
    @record = TriageRecord.create!(
      email_account: @account,
      email_message: @msg,
      category: "Security",
      urgency: "P1",
      confidence: 0.99,
      action_required: true,
      summary: "Critical failure",
      suggested_labels_data: [ "Security" ],
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "suspect",
      queue_state: TriageRecord::QUEUE_OPEN
    )
  end

  test "renders dashboard with pending cards and metrics" do
    get root_path(account_id: @account.id)
    assert_response :success
    assert_select ".brand-title", text: /Carnelian/
    assert_select ".glance-value", text: "1"
    assert_select ".action-subject", text: "Dashboard Test"
    assert_select ".urgency-p1", text: "P1"
  end

  test "renders unified all inboxes view by default" do
    get root_path
    assert_response :success
    assert_select ".command-title", text: "What needs your attention"
    assert_select ".action-subject", text: "Dashboard Test"
  end

  test "all-accounts Home lists Personal INBOX mail with Developer actionable mail" do
    @msg.update!(received_at: 1.hour.ago)
    personal = EmailAccount.create!(name: "Personal", email: "personal-unified@example.com")
    create_inbox_record(personal, "Personal inbox item", received_at: 10.minutes.ago, labels: [ "INBOX" ])

    get root_path
    assert_response :success
    assert_select ".action-subject", text: "Personal inbox item"
    assert_select ".action-subject", text: "Dashboard Test"
    assert_select ".action-identity span", text: /Personal/
    subjects = css_select(".action-subject").map { |node| node.text.strip }
    assert_equal [ "Personal inbox item", "Dashboard Test" ], subjects
  end

  test "hides promotional mail from Home" do
    @record.update!(
      status: TriageRecord::STATUS_AUTO_LABELED,
      category: "promotion",
      destination: "mute",
      queue_state: TriageRecord::QUEUE_DONE,
      applied_labels_data: []
    )

    get root_path(account_id: @account.id)
    assert_response :success
    assert_select ".action-subject", text: "Dashboard Test", count: 0
    assert_select ".calm-state"
  end

  test "Home omits action_required uncategorized mail" do
    @record.update!(category: "ops", destination: "focus", action_required: true, queue_state: TriageRecord::QUEUE_OPEN)

    get root_path(account_id: @account.id)
    assert_response :success
    assert_select ".action-subject", text: "Dashboard Test", count: 0
  end

  test "Personal Home lists current INBOX mail including uncategorized auto-labeled" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-home@example.com")
    older = create_inbox_record(personal, "Older inbox", received_at: 2.days.ago, labels: [ "INBOX" ])
    newer = create_inbox_record(personal, "Newer inbox", received_at: 1.hour.ago, labels: [ "INBOX", "UNREAD" ])
    create_inbox_record(personal, "Archived mail", received_at: 10.minutes.ago, labels: [ "UNREAD" ])

    get root_path(account_id: personal.id)
    assert_response :success
    assert_select ".command-title", text: "Current inbox"
    assert_select ".action-subject", text: "Newer inbox"
    assert_select ".action-subject", text: "Older inbox"
    assert_select ".action-subject", text: "Archived mail", count: 0
    assert_select ".action-subject", text: "Dashboard Test", count: 0
    subjects = css_select(".action-subject").map { |node| node.text.strip }
    assert_equal [ "Newer inbox", "Older inbox" ], subjects
    assert_equal older.email_account_id, newer.email_account_id
  end

  test "Personal Home glance counts are not limited to today" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-glance@example.com")
    record = create_inbox_record(personal, "Old digest", received_at: 3.days.ago, labels: [ "INBOX" ], category: "Digests")
    record.update_columns(created_at: 3.days.ago)

    get root_path(account_id: personal.id)
    assert_response :success
    assert_select ".glance-card.glance-attention .glance-value", text: "1"
    digest_card = css_select(".glance-card").find { |node| node.text.include?("Digests") }
    assert_equal "1", digest_card.at_css(".glance-value").text
  end

  test "Home keeps account filter and row actions for the phone layout" do
    get root_path
    assert_response :success
    assert_select "meta[name=viewport]"
    assert_select ".account-filter .account-filter-chip", minimum: 2
    assert_select ".action-card .action-card-actions"
  end

  test "Home rows show account badge snippet labels and the same Done action" do
    @msg.update!(snippet: "SYNTHETIC statement is ready.", sender: "Northwind Billing <billing@example.com>")
    @record.update!(applied_labels_data: [ "Security" ], summary: nil)

    get root_path(account_id: @account.id)
    assert_response :success
    assert_select ".account-chip", text: "Dash Test"
    assert_select ".action-summary", text: "SYNTHETIC statement is ready."
    assert_select ".label-pill", text: /Security/
    assert_select ".action-card-actions .btn", text: /Done/
    assert_select ".action-card-actions .btn", text: /Snooze/
    assert_select ".action-card-actions a", text: "Open"
  end

  test "Home account filter chips keep the same layout and switch accounts" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-filter@example.com")
    create_inbox_record(personal, "Personal only", received_at: 1.hour.ago, labels: [ "INBOX" ])

    get root_path
    assert_response :success
    assert_select ".account-filter a.account-filter-chip.on", text: "All"
    assert_select ".account-filter a[href=?]", root_path(account_id: personal.id), text: "Personal"
    assert_select ".action-subject", text: "Personal only"
    assert_select ".action-subject", text: "Dashboard Test"

    get root_path(account_id: personal.id)
    assert_response :success
    assert_select ".account-filter a.account-filter-chip.on", text: "Personal"
    assert_select ".action-subject", text: "Personal only"
    assert_select ".action-subject", text: "Dashboard Test", count: 0
    assert_select ".glance-grid"
  end

  test "glance links Digests Applications Security Uncategorized" do
    get root_path(account_id: @account.id)
    assert_response :success
    assert_select ".glance-label", text: "Digests"
    assert_select ".glance-label", text: "Applications"
    assert_select ".glance-label", text: "Security"
    assert_select ".glance-label", text: "Uncategorized"
    assert_select ".glance-label", text: "Briefing", count: 0
    assert_select ".glance-label", text: "Shipping", count: 0
  end

  private

  def create_inbox_record(account, subject, received_at:, labels:, category: nil)
    message = EmailMessage.create!(
      email_account: account,
      remote_id: subject.parameterize,
      sender: "sender@example.com",
      subject: subject,
      received_at: received_at,
      remote_labels_data: labels
    )
    TriageRecord.create!(
      email_account: account,
      email_message: message,
      category: category,
      urgency: "P3",
      confidence: 0.8,
      action_required: false,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold",
      queue_state: TriageRecord::QUEUE_DONE
    )
  end
end
