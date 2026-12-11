class CreateTriageRecords < ActiveRecord::Migration[8.1]
  def change
    create_table :triage_records do |t|
      t.references :email_message, null: false, foreign_key: true
      t.references :email_account, null: false, foreign_key: true
      t.string :category
      t.string :urgency
      t.float :confidence
      t.boolean :action_required
      t.text :summary
      t.text :suggested_labels
      t.text :applied_labels
      t.text :risk_indicators
      t.text :action_items
      t.string :status
      t.string :model_id
      t.datetime :reviewed_at
      t.text :user_feedback

      t.timestamps

      t.index :status
      t.index :category
      t.index :urgency
    end
  end
end
