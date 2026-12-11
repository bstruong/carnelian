class AddDestinationAndLeftInboxToTriageRecords < ActiveRecord::Migration[8.1]
  def change
    add_column :triage_records, :destination, :string
    add_column :triage_records, :left_inbox, :boolean, default: false, null: false
  end
end
