# frozen_string_literal: true

namespace :carnelian do
  namespace :triage do
    desc "Offline P/R vs test/fixtures/files/triage_cases.json (use RAILS_ENV=test)"
    task score: :environment do
      report = Carnelian::TriageScorer.score_file(Rails.root.join("test/fixtures/files/triage_cases.json"))
      puts "total=#{report[:total]} correct=#{report[:correct]} " \
           "macro_p=#{report[:macro][:precision].round(3)} macro_r=#{report[:macro][:recall].round(3)}"
      report[:per_class].sort.each do |cls, m|
        puts format("%-20s p=%.3f r=%.3f n=%d", cls, m[:precision], m[:recall], m[:support])
      end
    end
  end
end
