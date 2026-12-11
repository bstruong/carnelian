# frozen_string_literal: true

class CreateAnalyzeMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :analyze_messages do |t|
      t.references :analyze_chat, null: false, foreign_key: true
      t.string :role, null: false
      t.text :content, null: false

      t.timestamps
    end

    add_index :analyze_messages, [ :analyze_chat_id, :created_at ]
  end
end
