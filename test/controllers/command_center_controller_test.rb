# frozen_string_literal: true

require "test_helper"

class CommandCenterControllerTest < ActionDispatch::IntegrationTest
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Command Center", email: "command@example.com")
  end


  test "Process shows uncertain mail and supports a finite queue" do
    record = create_record("uncertain-1", category: "reference", destination: "hold",
      status: TriageRecord::STATUS_PENDING_APPROVAL, queue_state: TriageRecord::QUEUE_OPEN)

    get processing_queue_path(account_id: @account.id)

    assert_response :success
    assert_select ".command-title", text: "Process"
    assert_select ".process-card", count: 1
    assert_select ".queue-progress strong", text: "1"

    post route_triage_record_path(record),
      params: { destination: "hold", category: "receipt", action_required: false, train: false }
    record.reload
    assert_equal "receipt", record.category
    assert_empty record.applied_labels_data
    assert_equal TriageRecord::QUEUE_DONE, record.queue_state
    assert_not_nil record.resolved_at
    assert_equal 0, @account.triage_records.processing_queue.count
  end

  test "all-accounts Process lists Personal INBOX mail with Developer queue mail" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-all-process@example.com")
    create_personal_inbox(personal, "personal-all-inbox", received_at: 20.minutes.ago, labels: [ "INBOX" ])
    create_record("developer-queue", category: "reference", destination: "hold",
      status: TriageRecord::STATUS_PENDING_APPROVAL, queue_state: TriageRecord::QUEUE_OPEN)

    get processing_queue_path

    assert_response :success
    assert_select ".process-card", count: 2
    assert_select ".queue-progress strong", text: "2"
    assert_select "h2 a", text: "personal-all-inbox"
    assert_select "h2 a", text: "developer-queue"
    assert_select ".process-sender span", text: /Personal/
    assert_select ".decision-btn strong", text: "Done"
    assert_select ".decision-btn strong", text: "Focus"
  end

  test "Personal Process lists current INBOX mail newest first" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-process@example.com")
    create_personal_inbox(personal, "older-inbox", received_at: 2.days.ago, labels: [ "INBOX" ])
    create_personal_inbox(personal, "newer-inbox", received_at: 1.hour.ago, labels: [ "INBOX", "UNREAD" ])
    create_personal_inbox(personal, "archived-mail", received_at: 5.minutes.ago, labels: [ "UNREAD" ])

    get processing_queue_path(account_id: personal.id)

    assert_response :success
    assert_select ".command-title", text: "Process"
    assert_select ".process-card", count: 2
    assert_select ".queue-progress strong", text: "2"
    assert_select "h2 a", text: "newer-inbox"
    assert_select "h2 a", text: "older-inbox"
    assert_select "h2 a", text: "archived-mail", count: 0
    subjects = css_select(".process-card h2 a").map { |node| node.text.strip }
    assert_equal [ "newer-inbox", "older-inbox" ], subjects
    assert_select ".decision-btn strong", text: "Done"
    assert_select ".decision-btn strong", text: "Archive"
    assert_select ".decision-btn strong", text: "Focus", count: 0
  end

  test "Personal Process Done archives INBOX and keeps UNREAD" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-archive@example.com")
    record = create_personal_inbox(personal, "archive-me", received_at: 1.hour.ago, labels: [ "INBOX", "UNREAD" ])

    post done_triage_record_path(record)

    labels = record.email_message.reload.remote_labels_data
    refute_includes labels, "INBOX"
    assert_includes labels, "UNREAD"
    get processing_queue_path(account_id: personal.id)
    assert_select "h2 a", text: "archive-me", count: 0
  end

  test "Process account filter chips switch the list without changing the page" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-process-filter@example.com")
    create_personal_inbox(personal, "personal-filter-inbox", received_at: 1.hour.ago, labels: [ "INBOX" ])
    create_record("developer-filter-queue", category: "reference", destination: "hold",
      status: TriageRecord::STATUS_PENDING_APPROVAL, queue_state: TriageRecord::QUEUE_OPEN)

    get processing_queue_path
    assert_response :success
    assert_select ".command-title", text: "Process"
    assert_select ".account-filter a.account-filter-chip.on", text: "All"
    assert_select "h2 a", text: "personal-filter-inbox"
    assert_select "h2 a", text: "developer-filter-queue"

    get processing_queue_path(account_id: personal.id)
    assert_response :success
    assert_select ".command-title", text: "Process"
    assert_select ".account-filter a.account-filter-chip.on", text: "Personal"
    assert_select "h2 a", text: "personal-filter-inbox"
    assert_select "h2 a", text: "developer-filter-queue", count: 0
  end

  test "filters contain only their matching six-flat categories" do
    digest = create_record("digest-1", category: "Digests", destination: "briefing")
    create_record("security-1", category: "Security", destination: "suspect")

    get collection_path("digests", account_id: @account.id)

    assert_response :success
    assert_select ".command-title", text: "Digests"
    assert_select ".collection-subject", text: "digest-1"
    assert_select ".collection-subject", text: "security-1", count: 0

    get email_message_path(digest.email_message)
    assert_response :success
    assert_select ".message-sheet h1", text: "digest-1"
  end

  private

  def create_personal_inbox(account, subject, received_at:, labels:)
    message = EmailMessage.create!(
      email_account: account,
      remote_id: subject,
      sender: "sender@example.com",
      subject: subject,
      received_at: received_at,
      remote_labels_data: labels
    )
    TriageRecord.create!(
      email_account: account,
      email_message: message,
      category: nil,
      destination: "hold",
      urgency: "P4",
      confidence: 0.8,
      status: TriageRecord::STATUS_AUTO_LABELED,
      queue_state: TriageRecord::QUEUE_DONE
    )
  end

  def create_record(subject, category:, destination:, status: TriageRecord::STATUS_AUTO_LABELED,
    queue_state: TriageRecord::QUEUE_DONE)
    message = EmailMessage.create!(
      email_account: @account,
      remote_id: subject,
      sender: "sender@example.com",
      subject: subject,
      received_at: Time.current,
      remote_labels_data: [ "UNREAD" ]
    )
    TriageRecord.create!(
      email_account: @account,
      email_message: message,
      category: category,
      destination: destination,
      urgency: "P4",
      confidence: 0.9,
      status: status,
      queue_state: queue_state
    )
  end
end
