class AddSyncFailureNotifiedAtToEmailAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :email_accounts, :sync_failure_notified_at, :datetime
  end
end
