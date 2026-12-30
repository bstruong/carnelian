class CreateAccuracySamples < ActiveRecord::Migration[8.1]
  def change
    create_table :accuracy_samples do |t|
      t.references :email_account, null: false, foreign_key: true
      t.references :email_message, null: false, foreign_key: true, index: { unique: true }
      t.text :predicted_labels, null: false, default: "[]"
      t.float :confidence
      t.string :model_id
      t.string :stratum, null: false, default: "unlabeled"
      t.datetime :sampled_at, null: false

      t.timestamps
    end
  end
end
