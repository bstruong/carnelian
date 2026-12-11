class CreateSenderRules < ActiveRecord::Migration[8.1]
  def change
    create_table :sender_rules do |t|
      t.references :email_account, null: false, foreign_key: true
      t.string :pattern, null: false
      t.string :match_type, null: false, default: "email"
      t.string :destination, null: false
      t.string :source, null: false, default: "manual"

      t.timestamps
    end
    add_index :sender_rules, [ :email_account_id, :pattern ], unique: true
  end
end
