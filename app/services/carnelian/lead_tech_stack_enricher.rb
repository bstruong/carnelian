# frozen_string_literal: true

require "csv"
require "json"

module Carnelian
  # Backfills tech_stack on accepted founder/recruiter JSONL+CSV artifacts by
  # re-reading each source email. Skips rows that already have a concrete stack
  # unless force: true.
  class LeadTechStackEnricher
    Result = Struct.new(:updated, :skipped, :missing_message, :kind, :jsonl_path, :csv_path, keyword_init: true)

    attr_reader :kind, :model, :artifact_dir, :force, :use_llm

    def initialize(kind:, model: Carnelian::DEFAULT_MODEL_PRESET, artifact_dir: nil, force: false, use_llm: true)
      @kind = kind.to_sym
      raise ArgumentError, "unknown kind #{kind}" unless LeadExport::KINDS.key?(@kind)

      @model = model
      @artifact_dir = artifact_dir || ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts").to_s)
      @force = force
      @use_llm = use_llm
    end

    def run!
      $stdout.sync = true
      cfg = LeadExport::KINDS.fetch(kind)
      jsonl_path = File.join(artifact_dir, "#{cfg[:basename]}.jsonl")
      csv_path = File.join(artifact_dir, "#{cfg[:basename]}.csv")
      unless File.exist?(jsonl_path)
        puts "No artifact at #{jsonl_path}"
        return Result.new(updated: 0, skipped: 0, missing_message: 0, kind: kind, jsonl_path: jsonl_path, csv_path: csv_path)
      end

      rows = File.readlines(jsonl_path).filter_map do |line|
        next if line.blank?

        JSON.parse(line)
      rescue JSON::ParserError
        nil
      end

      updated = 0
      skipped = 0
      missing = 0

      puts "Enriching tech_stack for #{rows.size} #{kind} leads (force=#{force}, llm=#{use_llm})..."

      rows.each_with_index do |row, idx|
        existing = Carnelian::TechStackExtractor.merge_signals(row["tech_stack"], row["tech_signals"])
        if existing.present? && concrete_stack?(existing) && !force
          row["tech_stack"] = existing
          row["tech_signals"] = existing
          skipped += 1
          next
        end

        msg = find_message(row)
        unless msg
          missing += 1
          next
        end

        hydrate_body!(msg)
        extraction = Carnelian::TechStackExtractor.new(msg, model: model, use_llm: use_llm).extract!
        stack = Carnelian::TechStackExtractor.merge_signals(extraction.tech_stack, existing)
        row["tech_stack"] = stack
        row["tech_signals"] = stack
        row["tech_stack_source"] = extraction.source
        updated += 1
        puts "  [#{idx + 1}/#{rows.size}] #{row['message_id']}: #{stack.presence || '(none)'} (#{extraction.source})"
      end

      rewrite_jsonl!(jsonl_path, rows)
      rewrite_csv!(csv_path, rows)
      puts "Done. updated=#{updated} skipped=#{skipped} missing_message=#{missing}"

      Result.new(
        updated: updated,
        skipped: skipped,
        missing_message: missing,
        kind: kind,
        jsonl_path: jsonl_path,
        csv_path: csv_path
      )
    end

    private

    def find_message(row)
      EmailMessage.find_by(remote_id: row["message_id"]) ||
        (row["local_id"].present? ? EmailMessage.find_by(id: row["local_id"]) : nil)
    end

    def concrete_stack?(value)
      tokens = value.to_s.split(",").map(&:strip).reject(&:blank?)
      return false if tokens.empty?

      vague = %w[ai ai-powered ml fullstack full-stack full\ stack software\ engineers backend frontend platform]
      tokens.any? { |t| !vague.include?(t.downcase) }
    end

    def hydrate_body!(msg)
      return if msg.body_plain.to_s.strip.present? || msg.body_html.to_s.strip.present?

      client = msg.email_account.client
      return unless client.respond_to?(:fetch_full_message)

      raw = with_gmail_retry { client.fetch_full_message(msg.remote_id) }
      return if raw.blank?

      attrs = raw.is_a?(Hash) ? raw : {}
      plain = attrs[:body_plain] || attrs["body_plain"]
      html = attrs[:body_html] || attrs["body_html"]
      return if plain.blank? && html.blank?

      msg.update!(
        body_plain: utf8_text(plain.presence || msg.body_plain),
        body_html: utf8_text(html.presence || msg.body_html),
        snippet: utf8_text((attrs[:snippet] || attrs["snippet"]).presence || msg.snippet),
        subject: utf8_text((attrs[:subject] || attrs["subject"]).presence || msg.subject)
      )
      sleep 0.35 unless Rails.env.test?
    rescue StandardError => e
      puts "    hydrate failed #{msg.remote_id}: #{e.class}: #{e.message}"
    end

    def with_gmail_retry
      attempt = 0
      begin
        attempt += 1
        yield
      rescue Google::Apis::ClientError => e
        raise unless e.message.to_s.match?(/quota|rate limit|user-rate/i) && attempt < 8

        sleep_for = Rails.env.test? ? 0 : 60 * attempt
        puts "    Gmail quota; sleeping #{sleep_for}s (attempt #{attempt})"
        sleep sleep_for if sleep_for.positive?
        retry
      end
    end

    def utf8_text(value)
      str = value.to_s.dup
      str.force_encoding(Encoding::UTF_8)
      str = str.encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless str.valid_encoding?
      str
    end

    def rewrite_jsonl!(path, rows)
      File.open(path, "w") do |f|
        rows.each { |row| f.puts(row.to_json) }
      end
    end

    def rewrite_csv!(path, rows)
      return if rows.empty?

      export = LeadExport.new(kind: kind, accounts: [], artifact_dir: artifact_dir)
      headers = export.send(:csv_headers, kind)
      CSV.open(path, "w") do |csv|
        csv << headers
        rows.each do |row|
          csv << csv_row_values(row)
        end
      end
    end

    def csv_row_values(row)
      case kind
      when :founder
        [
          row["date"], row["account"], row["person_name"], row["person_email"], row["title"],
          row["company"], row["stage"], row["location"], row["intent"], row["freelance_fit"],
          row["tech_stack"].presence || row["tech_signals"],
          row["confidence"], row["summary"], row["deterministic_reasons"], row["labels"], row["message_id"]
        ]
      when :recruiter
        [
          row["date"], row["account"], row["recruiter_name"], row["recruiter_email"], row["recruiter_type"],
          row["company"], row["role_title"], row["seniority"], row["comp_signal"], row["location"],
          row["tech_stack"].presence || row["tech_signals"],
          row["confidence"], row["summary"], row["deterministic_reasons"], row["labels"], row["message_id"]
        ]
      end
    end
  end
end
