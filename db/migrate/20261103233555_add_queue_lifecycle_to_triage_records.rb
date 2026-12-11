class AddQueueLifecycleToTriageRecords < ActiveRecord::Migration[8.1]
  def change
    add_column :triage_records, :queue_state, :string, null: false, default: "open"
    add_column :triage_records, :resolved_at, :datetime
    add_column :triage_records, :snoozed_until, :datetime
    add_column :triage_records, :classification_version, :string, null: false, default: "v2"

    add_index :triage_records, [ :queue_state, :destination, :action_required ],
      name: "index_triage_records_on_queue_and_destination"
    add_index :triage_records, :snoozed_until
  end
end
