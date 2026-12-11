class CreateEmailAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :email_accounts do |t|
      t.string :name
      t.string :email
      t.string :provider
      t.boolean :active
      t.text :taxonomy
      t.text :settings
      t.string :access_token
      t.string :refresh_token
      t.datetime :token_expires_at
      t.string :client_id
      t.string :client_secret
      t.string :sync_cursor
      t.datetime :last_synced_at

      t.timestamps
    end
  end
end
