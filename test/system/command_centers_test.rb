require "application_system_test_case"

class CommandCentersTest < ApplicationSystemTestCase
  setup do
    @account = EmailAccount.create!(name: "System Mail", email: "system@example.com")
    message = EmailMessage.create!(
      email_account: @account,
      remote_id: "system-action",
      sender: "person@example.com",
      subject: "Please approve the launch",
      received_at: Time.current,
      remote_labels_data: [ "INBOX", "UNREAD" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: message,
      category: "Interviews",
      urgency: "P2",
      confidence: 0.9,
      action_required: true,
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "focus",
      queue_state: TriageRecord::QUEUE_OPEN
    )
  end

  test "moves between the action-first Home, Today, and Process views" do
    visit root_url(account_id: @account.id)
    assert_selector "h1", text: "What needs your attention"
    assert_link "Please approve the launch"

    click_link "Today", match: :first
    assert_selector "h1", text: "Today"
    assert_text "Needs your attention"

    click_link "Process", match: :first
    assert_selector "h1", text: "Process"
    assert_text "Please approve the launch"
  end
end
