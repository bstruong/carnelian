class CreateSenderStats < ActiveRecord::Migration[8.1]
  def change
    create_table :sender_stats do |t|
      t.references :email_account, null: false, foreign_key: true
      t.string :address, null: false
      t.integer :seen_count, null: false, default: 0
      t.integer :focus_count, null: false, default: 0
      t.datetime :last_seen_at

      t.timestamps
    end
    add_index :sender_stats, [ :email_account_id, :address ], unique: true
  end
end
