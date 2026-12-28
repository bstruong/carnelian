class CreateCategoryLabelMappings < ActiveRecord::Migration[8.1]
  def change
    create_table :category_label_mappings do |t|
      t.references :email_account, null: false, foreign_key: true
      t.string :internal_category, null: false
      t.string :gmail_label_id

      t.timestamps
    end

    add_index :category_label_mappings, [ :email_account_id, :internal_category ], unique: true
  end
end
