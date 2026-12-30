class CreateCorrections < ActiveRecord::Migration[8.1]
  def change
    create_table :corrections do |t|
      t.references :email_account, null: false, foreign_key: true
      t.references :email_message, null: false, foreign_key: true
      t.text :from_labels, null: false, default: "[]"
      t.text :to_labels, null: false, default: "[]"
      t.string :source, null: false

      t.timestamps
    end
    add_index :corrections, [ :email_message_id, :created_at ]
  end
end
