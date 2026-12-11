class RenameSenderRuleDestinationsToFocusHoldBriefing < ActiveRecord::Migration[8.1]
  MAPPING = {
    "inbox" => "focus",
    "later" => "hold",
    "news" => "briefing",
    "quarantine" => "suspect",
    "blackhole" => "mute"
  }.freeze

  def up
    MAPPING.each do |from, to|
      execute <<~SQL.squish
        UPDATE sender_rules SET destination = '#{to}' WHERE destination = '#{from}'
      SQL
      execute <<~SQL.squish
        UPDATE triage_records SET destination = '#{to}' WHERE destination = '#{from}'
      SQL
    end
  end

  def down
    MAPPING.invert.each do |from, to|
      execute <<~SQL.squish
        UPDATE sender_rules SET destination = '#{to}' WHERE destination = '#{from}'
      SQL
      execute <<~SQL.squish
        UPDATE triage_records SET destination = '#{to}' WHERE destination = '#{from}'
      SQL
    end
  end
end
