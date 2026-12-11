class CreateDigestDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :digest_deliveries do |t|
      t.references :email_account, null: false, foreign_key: true
      t.string :period, null: false, default: "daily"
      t.datetime :generated_at, null: false
      t.integer :item_count, null: false, default: 0
      t.string :status, null: false, default: "ready"
      t.text :item_ids

      t.timestamps
    end
    add_index :digest_deliveries, [ :email_account_id, :generated_at ]
  end
end
