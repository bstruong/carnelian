# frozen_string_literal: true

namespace :carnelian do
  namespace :eval do
    desc "Sample recent mail per account and store dry-run 12B predictions"
    task :sample, [ :limit, :account ] => :environment do |_task, args|
      limit = (args[:limit].presence || 100).to_i
      accounts = EmailAccount.active.order(:id)
      if args[:account].present?
        key = args[:account].to_s
        accounts = accounts.where(id: key).or(accounts.where(name: key))
      end
      abort "no matching active accounts" if accounts.none?

      accounts.each do |account|
        rows = Carnelian::Eval::AccuracySampler.call(account: account, limit: limit)
        puts "#{account.name}: sampled=#{rows.size} limit=#{limit}"
      end
    end

    desc "Score the golden set from DB corrections, or CARNELIAN_GOLDEN_SET_PATH"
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
