# frozen_string_literal: true

require "test_helper"

class InboxSessionTest < ActiveSupport::TestCase
  setup do
    @developer = EmailAccount.create!(name: "Developer", email: "developer-session@example.com")
    @personal = EmailAccount.create!(name: "Personal", email: "personal-session@example.com")
    @dev_record = create_record(@developer, "dev-action", received_at: 2.hours.ago, labels: [ "UNREAD" ],
      category: "Interviews", action_required: true, queue_state: TriageRecord::QUEUE_OPEN,
      status: TriageRecord::STATUS_PENDING_APPROVAL, destination: "focus")
    @personal_record = create_record(@personal, "personal-inbox", received_at: 30.minutes.ago, labels: [ "INBOX" ],
      category: nil, action_required: false, queue_state: TriageRecord::QUEUE_DONE,
      status: TriageRecord::STATUS_AUTO_LABELED, destination: "hold")
    create_record(@personal, "personal-archived", received_at: 5.minutes.ago, labels: [ "UNREAD" ],
      category: nil, action_required: false, queue_state: TriageRecord::QUEUE_DONE,
      status: TriageRecord::STATUS_AUTO_LABELED, destination: "hold")
  end

  test "all-accounts home unions personal INBOX with developer actionable newest first" do
    session = Carnelian::InboxSession.new(accounts: [ @developer, @personal ])
    assert_equal [ @personal_record.id, @dev_record.id ], session.home_records.map(&:id)
  end

  test "account filter keeps each account on its current routing list" do
    personal = Carnelian::InboxSession.new(accounts: [ @developer, @personal ], current_account: @personal)
    developer = Carnelian::InboxSession.new(accounts: [ @developer, @personal ], current_account: @developer)
    assert_equal [ @personal_record.id ], personal.home_records.map(&:id)
    assert_equal [ @dev_record.id ], developer.home_records.map(&:id)
  end

  test "all-accounts process count includes personal INBOX mail" do
    session = Carnelian::InboxSession.new(accounts: [ @developer, @personal ])
    assert_equal 2, session.process_count
  end

  test "all-accounts process lists personal INBOX mail newest first" do
    session = Carnelian::InboxSession.new(accounts: [ @developer, @personal ])
    assert_equal [ @personal_record.id, @dev_record.id ], session.process_records.map(&:id)
  end

  private

  def create_record(account, subject, received_at:, labels:, category:, action_required:, queue_state:, status:, destination:)
    message = EmailMessage.create!(
      email_account: account, remote_id: subject, subject: subject,
      received_at: received_at, remote_labels_data: labels
    )
    TriageRecord.create!(
      email_account: account, email_message: message, category: category, urgency: "P3",
      confidence: 0.9, action_required: action_required, status: status,
      destination: destination, queue_state: queue_state
    )
  end
end
