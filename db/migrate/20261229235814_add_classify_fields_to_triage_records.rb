class AddClassifyFieldsToTriageRecords < ActiveRecord::Migration[8.1]
  def change
    add_column :triage_records, :confidence_band, :string
    add_column :triage_records, :classifier_labels, :text
    add_column :triage_records, :classified_at, :datetime
    add_column :triage_records, :classify_pending, :boolean, default: false, null: false
    add_index :triage_records, :confidence_band
    add_index :triage_records, :classify_pending
  end
end
