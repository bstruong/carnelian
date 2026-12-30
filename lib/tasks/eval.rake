# frozen_string_literal: true

namespace :carnelian do
  namespace :eval do
    desc "Score the on-host golden set (CARNELIAN_GOLDEN_SET_PATH)"
    task run: :environment do
      report = Carnelian::Eval::Runner.call
      puts "n=#{report[:n]} accuracy=#{report[:accuracy].round(4)} " \
           "needs_review_rate=#{report[:needs_review_rate].round(4)} model=#{report[:model_id]}"
      report[:per_label].sort.each do |label, metrics|
        puts format("%-20s p=%.3f r=%.3f n=%d", label, metrics[:precision], metrics[:recall], metrics[:support])
      end
    end

    desc "Fail if golden-set accuracy regresses beyond CARNELIAN_EVAL_TOLERANCE"
    task gate: :environment do
      result = Carnelian::Eval::Gate.call
      puts "gated accuracy=#{result[:accuracy].round(4)} needs_review_rate=#{result[:needs_review_rate].round(4)}"
    rescue Carnelian::Eval::Gate::Error, Carnelian::Eval::GoldenSet::Error, Carnelian::Eval::Runner::Error => e
      abort e.message
    end
  end
end
