# frozen_string_literal: true

class RemapTriageCategoriesToSixFlatGmailLabels < ActiveRecord::Migration[8.1]
  # Remap triage_records.category onto the six flat Gmail names (or NULL).
  # People → uncategorized (no Recruiters auto-map). Irreversible data remap.
  TO_FLAT = {
    "newsletter" => "Digests",
    "application" => "Applications",
    "phishing_threat" => "Security",
    "security" => "Security"
  }.freeze

  TO_NULL = %w[
    receipt shipping ops reference important actionable people People
    Focus Hold Briefing Ignore Ops Money Receipts Shipping Suspect
  ].freeze

  def up
    TO_FLAT.each do |from, to|
      execute <<~SQL.squish
        UPDATE triage_records SET category = '#{to}' WHERE category = '#{from}'
      SQL
    end
    TO_NULL.each do |from|
      execute <<~SQL.squish
        UPDATE triage_records SET category = NULL WHERE category = '#{from}'
      SQL
    end
    execute <<~SQL.squish
      UPDATE triage_records SET destination = 'mute'
      WHERE category IN ('promotion', 'spam') AND (destination IS NULL OR destination != 'mute')
    SQL
    execute <<~SQL.squish
      UPDATE triage_records SET category = NULL WHERE category IN ('promotion', 'spam')
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
