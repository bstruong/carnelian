# frozen_string_literal: true

class AddSyncStatusToEmailAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :email_accounts, :last_sync_status, :string
    add_column :email_accounts, :last_sync_error, :text
    add_column :email_accounts, :sync_started_at, :datetime
  end
end
