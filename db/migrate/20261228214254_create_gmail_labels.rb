class CreateGmailLabels < ActiveRecord::Migration[8.1]
  def change
    create_table :gmail_labels do |t|
      t.references :email_account, null: false, foreign_key: true
      t.string :gmail_label_id, null: false
      t.string :name, null: false

      t.timestamps
    end

    add_index :gmail_labels, [ :email_account_id, :gmail_label_id ], unique: true
  end
end
