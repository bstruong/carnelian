class AddRankScoreAndReasonsToTriageRecords < ActiveRecord::Migration[8.1]
  def change
    add_column :triage_records, :rank_score, :integer
    add_column :triage_records, :reasons, :text
    add_column :triage_records, :enrichment_model_id, :string
  end
end
