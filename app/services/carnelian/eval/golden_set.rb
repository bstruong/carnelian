# frozen_string_literal: true

module Carnelian
  module Eval
    # Loads the on-host golden set. Content never belongs in git.
    class GoldenSet
      class Error < StandardError; end

      REQUIRED = %w[id account from subject labels].freeze

      def self.load(path = ENV["CARNELIAN_GOLDEN_SET_PATH"])
        return load_database if path.to_s.strip.empty?

        file = Pathname(path).expand_path
        raise Error, "golden set path is missing" unless file.file?

        refuse_tracked_tree!(file)
        rows = parse(file)
        raise Error, "golden set is empty" if rows.empty?

        rows.each_with_index.map { |row, index| validate!(row, index) }
      end

      def self.load_database
        latest_ids = Correction.group(:email_message_id).maximum(:id).values
        rows = Correction.where(id: latest_ids).includes(:email_account, :email_message).order(:id).map { |correction| row_for(correction) }
        raise Error, "golden set is empty" if rows.empty?

        rows.each_with_index.map { |row, index| validate!(row, index) }
      end
      private_class_method :load_database

      def self.row_for(correction)
        message = correction.email_message
        {
          "id" => "correction-#{correction.id}",
          "account" => correction.email_account.name,
          "from" => message.sender.to_s,
          "subject" => message.subject.to_s,
          "labels" => correction.to_labels_data,
          "snippet" => message.snippet.to_s,
          "email_message_id" => message.id
        }
      end
      private_class_method :row_for

      def self.parse(file)
        text = file.read
        if file.extname == ".jsonl"
          text.each_line.filter_map { |line| line.strip.presence && JSON.parse(line) }
        else
          parsed = JSON.parse(text)
          raise Error, "golden set JSON must be an array" unless parsed.is_a?(Array)

          parsed
        end
      rescue JSON::ParserError => e
        raise Error, "golden set is not valid JSON: #{e.message}"
      end
      private_class_method :parse

      def self.validate!(row, index)
        raise Error, "golden set row #{index} must be an object" unless row.is_a?(Hash)

        missing = REQUIRED.reject { |key| row.key?(key) }
        raise Error, "golden set row #{index} missing #{missing.join(", ")}" if missing.any?
        raise Error, "golden set row #{index} labels must be an array" unless row["labels"].is_a?(Array)
        raise Error, "golden set row #{index} id is blank" if row["id"].to_s.strip.empty?
        raise Error, "golden set row #{index} account is blank" if row["account"].to_s.strip.empty?

        row
      end
      private_class_method :validate!

      def self.refuse_tracked_tree!(file)
        root = Rails.root.expand_path
        return unless file.to_s.start_with?("#{root}/")
        return if file.to_s.start_with?("#{root}/tmp/")

        raise Error, "golden set must live outside the git work tree"
      end
      private_class_method :refuse_tracked_tree!
    end
  end
end
