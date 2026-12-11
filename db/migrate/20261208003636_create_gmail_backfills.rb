# frozen_string_literal: true

class CreateGmailBackfills < ActiveRecord::Migration[8.1]
  def change
    create_table :gmail_backfills do |t|
      t.references :email_account, null: false, foreign_key: true
      t.date :start_on, null: false
      t.date :end_on
      t.string :status, null: false, default: "queued"
      t.string :page_token
      t.integer :fetched_count, null: false, default: 0
      t.integer :new_count, null: false, default: 0
      t.integer :skipped_count, null: false, default: 0
      t.integer :error_count, null: false, default: 0
      t.integer :triaged_count, null: false, default: 0
      t.text :last_error
      t.datetime :started_at
      t.datetime :finished_at
      t.datetime :failure_notified_at

      t.timestamps
    end

    add_index :gmail_backfills, [ :email_account_id, :status ]
    add_index :gmail_backfills, :created_at
  end
end
