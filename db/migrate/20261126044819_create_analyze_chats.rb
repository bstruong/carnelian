# frozen_string_literal: true

class CreateAnalyzeChats < ActiveRecord::Migration[8.1]
  def change
    create_table :analyze_chats do |t|
      t.references :email_account, null: false, foreign_key: true
      t.string :thread_id, null: false
      t.string :opportunity_key, null: false

      t.timestamps
    end

    add_index :analyze_chats, [ :email_account_id, :thread_id ], unique: true
    add_index :analyze_chats, :opportunity_key
  end
end
