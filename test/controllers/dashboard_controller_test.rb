# frozen_string_literal: true

require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  setup do
    @account = EmailAccount.create!(name: "Dash Test", email: "dash_test@example.com")
    @msg = EmailMessage.create!(email_account: @account, remote_id: "m-dash-1", subject: "Dashboard Test")
    @record = TriageRecord.create!(
      email_account: @account,
      email_message: @msg,
      category: "ops",
      urgency: "P1",
      confidence: 0.99,
      action_required: true,
      summary: "Critical failure",
      suggested_labels_data: ["Action/P1-Urgent"],
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "focus"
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

  test "hides promotional mail from Home" do
    @record.update!(
      status: TriageRecord::STATUS_AUTO_LABELED,
      category: "promotion",
      destination: "mute",
      queue_state: TriageRecord::QUEUE_DONE,
      applied_labels_data: [ "Ignore" ]
    )

    get root_path(account_id: @account.id)
    assert_response :success
    assert_select ".action-subject", text: "Dashboard Test", count: 0
    assert_select ".calm-state"
  end
end
