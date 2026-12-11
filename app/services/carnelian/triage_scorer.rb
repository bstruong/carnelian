# frozen_string_literal: true

module Carnelian
  # Offline precision/recall of DeterministicRanker vs golden triage fixtures.
  class TriageScorer
    def self.score_file(path)
      cases = JSON.parse(File.read(path)).map { |c| score_case(c) }
      per_class = aggregate(cases)
      macro_vals = per_class.values
      macro = {
        precision: macro_vals.sum { |m| m[:precision] } / macro_vals.size.to_f,
        recall: macro_vals.sum { |m| m[:recall] } / macro_vals.size.to_f
      }
      { total: cases.size, correct: cases.count { |r| r[:ok] }, per_class: per_class, macro: macro, cases: cases }
    end

    def self.score_case(c)
      account = EmailAccount.create!(name: "Score-#{c["id"]}", email: "score-#{c["id"]}@example.com")
      account.update!(settings: EmailAccount::DEFAULT_SETTINGS.merge(c["settings"] || {}).to_json)
      DefaultSenderRules.apply!(account)
      msg = EmailMessage.create!(
        email_account: account, remote_id: "score-#{c["id"]}", sender: c["from"], subject: c["subject"],
        body_plain: c["body"].to_s, snippet: c["body"].to_s.truncate(140),
        raw_headers_data: c["headers"] || {}, remote_labels_data: c["labels"] || []
      )
      d = DeterministicRanker.new(msg).rank
      exp = c.fetch("expect")
      ok = d.destination == exp["destination"] && d.category == exp["category"]
      { id: c["id"], class: c["class"], expected_destination: exp["destination"], actual_destination: d.destination,
        expected_category: exp["category"], actual_category: d.category, ok: ok }
    ensure
      account&.destroy
    end

    def self.aggregate(results)
      by = results.group_by { |r| r[:class] }
      by.transform_values do |rows|
        tp = rows.count { |r| r[:ok] }
        support = rows.size
        ratio = support.positive? ? tp.fdiv(support) : 0.0
        { precision: ratio, recall: ratio, support: support, tp: tp, fp: support - tp, fn: support - tp }
      end
    end
    private_class_method :score_case, :aggregate
  end
end
