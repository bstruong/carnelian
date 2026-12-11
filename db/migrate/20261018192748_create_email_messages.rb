class CreateEmailMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :email_messages do |t|
      t.references :email_account, null: false, foreign_key: true
      t.string :remote_id
      t.string :thread_id
      t.string :sender
      t.string :recipient
      t.string :subject
      t.text :snippet
      t.text :body_plain
      t.text :body_html
      t.datetime :received_at
      t.text :raw_headers
      t.text :remote_labels

      t.timestamps

      t.index [ :email_account_id, :remote_id ], unique: true
      t.index :thread_id
    end
  end
end
