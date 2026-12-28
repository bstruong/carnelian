# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261228210548_dedupe_and_unique_triage_records")

class DedupeAndUniqueTriageRecordsTest < ActiveSupport::TestCase
  test "dedupes duplicate triage rows and enforces one record per message" do
    account = EmailAccount.create!(name: "Dedup", email: "dedup@example.com")
    message = EmailMessage.create!(
      email_account: account, remote_id: "m-dup", sender: "x@example.com", subject: "dup"
    )
    attrs = {
      email_account_id: account.id, email_message_id: message.id, category: nil,
      urgency: "P4", confidence: 0.9, status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "hold", queue_state: TriageRecord::QUEUE_OPEN,
      created_at: Time.current, updated_at: Time.current
    }

    connection = ActiveRecord::Base.connection
    connection.remove_index :triage_records, :email_message_id
    connection.add_index :triage_records, :email_message_id
    connection.execute(
      "INSERT INTO triage_records (#{attrs.keys.join(', ')}) VALUES (#{attrs.values.map { |v| connection.quote(v) }.join(', ')})"
    )
    connection.execute(
      "INSERT INTO triage_records (#{attrs.keys.join(', ')}) VALUES (#{attrs.values.map { |v| connection.quote(v) }.join(', ')})"
    )
    assert_equal 2, TriageRecord.where(email_message_id: message.id).count

    DedupeAndUniqueTriageRecords.new.up

    assert_equal 1, TriageRecord.where(email_message_id: message.id).count
    assert_raises(ActiveRecord::RecordNotUnique) do
      connection.execute(
        "INSERT INTO triage_records (#{attrs.keys.join(', ')}) VALUES (#{attrs.values.map { |v| connection.quote(v) }.join(', ')})"
      )
    end
  end
end
