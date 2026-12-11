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
    assert_includes record.applied_labels_data, "Receipts"
    assert_equal TriageRecord::QUEUE_DONE, record.queue_state
    assert_not_nil record.resolved_at
    assert_equal 0, @account.triage_records.processing_queue.count
  end

  test "collections contain only their matching categories" do
    receipt = create_record("receipt-1", category: "receipt", destination: "hold")
    create_record("shipping-1", category: "shipping", destination: "hold")

    get collection_path("receipts", account_id: @account.id)

    assert_response :success
    assert_select ".collection-subject", text: "receipt-1"
    assert_select ".collection-subject", text: "shipping-1", count: 0

    get email_message_path(receipt.email_message)
    assert_response :success
    assert_select ".message-sheet h1", text: "receipt-1"
  end

  private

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
