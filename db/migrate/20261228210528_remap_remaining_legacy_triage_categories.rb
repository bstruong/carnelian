# frozen_string_literal: true

class RemapRemainingLegacyTriageCategories < ActiveRecord::Migration[8.1]
  # Rows written after the six-flat remap may still carry legacy categories
  # and suggested labels. Irreversible data remap.
  TO_FLAT = {
    "newsletter" => "Digests",
    "application" => "Applications",
    "phishing_threat" => "Security",
    "security" => "Security"
  }.freeze

  TO_NULL = %w[
    receipt shipping ops reference important actionable people People
    Focus Hold Briefing Ignore Ops Money Receipts Shipping Suspect
    promotion spam
  ].freeze

  LEGACY_LABELS = %w[Hold Receipts Shipping Focus People Money].freeze

  def up
    TO_FLAT.each do |from, to|
      execute <<~SQL.squish
        UPDATE triage_records SET category = '#{to}' WHERE category = '#{from}'
      SQL
    end
    execute <<~SQL.squish
      UPDATE triage_records SET destination = 'mute'
      WHERE category IN ('promotion', 'spam') AND (destination IS NULL OR destination != 'mute')
    SQL
    TO_NULL.each do |from|
      execute <<~SQL.squish
        UPDATE triage_records SET category = NULL WHERE category = '#{from}'
      SQL
    end

    select_rows("SELECT id, suggested_labels, applied_labels FROM triage_records").each do |id, suggested, applied|
      next_suggested = strip_legacy_labels(suggested)
      next_applied = strip_legacy_labels(applied)
      next if next_suggested == suggested && next_applied == applied

      execute <<~SQL.squish
        UPDATE triage_records
        SET suggested_labels = #{quote(next_suggested)}, applied_labels = #{quote(next_applied)}
        WHERE id = #{id.to_i}
      SQL
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def strip_legacy_labels(raw)
    return raw if raw.blank?

    labels = JSON.parse(raw)
    return raw unless labels.is_a?(Array)

    kept = labels.reject { |label| LEGACY_LABELS.include?(label.to_s) }
    kept == labels ? raw : kept.to_json
  rescue JSON::ParserError
    raw
  end
end
