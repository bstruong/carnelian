# frozen_string_literal: true

class DedupeAndUniqueTriageRecords < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL.squish
      DELETE FROM triage_records
      WHERE id NOT IN (SELECT MIN(id) FROM triage_records GROUP BY email_message_id)
    SQL
    remove_index :triage_records, :email_message_id
    add_index :triage_records, :email_message_id, unique: true
  end

  def down
    remove_index :triage_records, :email_message_id
    add_index :triage_records, :email_message_id
  end
end
