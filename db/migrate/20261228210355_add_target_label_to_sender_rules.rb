class AddTargetLabelToSenderRules < ActiveRecord::Migration[8.1]
  def change
    add_column :sender_rules, :target_label, :string
  end
end
