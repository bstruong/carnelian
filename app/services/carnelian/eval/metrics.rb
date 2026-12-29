# frozen_string_literal: true

module Carnelian
  module Eval
    # Per-label precision/recall, exact-set accuracy, and Needs-review rate.
    class Metrics
      class Error < StandardError; end

      def self.score(rows)
        raise Error, "eval rows are empty" if rows.blank?

        labels = rows.flat_map { |row| Array(row[:gold]) + Array(row[:pred]) }.map(&:to_s).uniq.sort
        per_label = labels.index_with { |label| label_scores(rows, label) }
        n = rows.size
        {
          n: n,
          accuracy: rows.count { |row| normalize(row[:gold]) == normalize(row[:pred]) }.fdiv(n),
          needs_review_rate: rows.count { |row| row[:needs_review] }.fdiv(n),
          per_label: per_label
        }
      end

      def self.label_scores(rows, label)
        tp = fp = fn = 0
        rows.each do |row|
          gold = normalize(row[:gold]).include?(label)
          pred = normalize(row[:pred]).include?(label)
          tp += 1 if gold && pred
          fp += 1 if pred && !gold
          fn += 1 if gold && !pred
        end
        {
          precision: ratio(tp, tp + fp),
          recall: ratio(tp, tp + fn),
          support: tp + fn,
          tp: tp, fp: fp, fn: fn
        }
      end
      private_class_method :label_scores

      def self.normalize(labels)
        Array(labels).map(&:to_s).uniq.sort
      end
      private_class_method :normalize

      def self.ratio(num, den)
        den.positive? ? num.fdiv(den) : 0.0
      end
      private_class_method :ratio
    end
  end
end
