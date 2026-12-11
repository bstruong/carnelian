# frozen_string_literal: true

require "csv"
require "json"
require "set"

module Carnelian
  # Shared founder/recruiter export runner. Optional year: limits to messages
  # received in that calendar year (local time UTC).
  class LeadExport
    KINDS = {
      founder: {
        label: "FOUNDER / OPERATOR",
        candidate: Carnelian::FounderLeadCandidate,
        extractor: Carnelian::FounderLeadExtractor,
        basename: "founder_leads",
        email_key: "person_email",
        title_key: "title",
        company_key: "company"
      },
      recruiter: {
        label: "RECRUITER / AGENCY DEMAND",
        candidate: Carnelian::RecruiterLeadCandidate,
        extractor: Carnelian::RecruiterLeadExtractor,
        basename: "recruiter_leads",
        email_key: "recruiter_email",
        title_key: "role_title",
        company_key: "company"
      }
    }.freeze

    Result = Struct.new(:accepted, :rejected, :skipped, :csv_path, :jsonl_path, :rejected_path, :snapshot_path, keyword_init: true)

    attr_reader :kind, :accounts, :model, :year, :artifact_dir

    def initialize(kind:, accounts:, model: nil, year: nil, artifact_dir: nil)
      @kind = kind.to_sym
      raise ArgumentError, "unknown kind #{kind}" unless KINDS.key?(@kind)

      @accounts = Array(accounts)
      @model = model
      @year = year&.to_i
      @artifact_dir = artifact_dir || ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts").to_s)
    end

    def run!
      $stdout.sync = true
      FileUtils.mkdir_p(artifact_dir)
      cfg = KINDS.fetch(kind)
      csv_path = File.join(artifact_dir, "#{cfg[:basename]}.csv")
      jsonl_path = File.join(artifact_dir, "#{cfg[:basename]}.jsonl")
      rejected_path = File.join(artifact_dir, "#{cfg[:basename]}_rejected.jsonl")
      snapshot_path = year ? File.join(artifact_dir, "#{cfg[:basename]}_through_#{year}.csv") : nil

      seen_ids = load_seen_ids(jsonl_path)
      write_csv_header = !File.exist?(csv_path) || File.size(csv_path).zero?

      puts "\n" + ("=" * 70)
      puts "  CARNELIAN — #{cfg[:label]} EXPORT"
      puts "  Year: #{year || "all"} | Accounts: #{accounts.map(&:email).join(", ")}"
      puts "  Skipping #{seen_ids.size} already-exported message IDs"
      puts ("=" * 70) + "\n"

      accepted = 0
      rejected = 0
      skipped = 0

      CSV.open(csv_path, write_csv_header ? "w" : "a") do |csv|
        csv << csv_headers(kind) if write_csv_header

        accounts.each do |account|
          scope = account.email_messages.includes(:triage_record).reorder(received_at: :desc, id: :desc)
          scope = scope.where(received_at: year_range) if year

          scope.find_each do |msg|
            if seen_ids.include?(msg.remote_id.to_s) || seen_ids.include?(msg.id.to_s)
              skipped += 1
              next
            end

            candidate = cfg[:candidate].evaluate(msg)
            unless candidate.candidate?
              append_reject(rejected_path, msg, account, candidate, stage: "deterministic")
              rejected += 1
              next
            end

            extraction = cfg[:extractor].new(msg, candidate: candidate, model: model).extract!
            unless extraction.accepted?
              append_reject(rejected_path, msg, account, candidate, stage: "watchtower", extraction: extraction)
              rejected += 1
              next
            end

            row = build_row(kind, msg, account, candidate, extraction)
            csv << row_values(kind, row)
            File.open(jsonl_path, "a") { |f| f.puts(row.to_json) }
            seen_ids << msg.remote_id.to_s
            accepted += 1
            email = row[cfg[:email_key].to_sym] || row[cfg[:email_key]]
            company = row[cfg[:company_key].to_sym] || row[cfg[:company_key]]
            title = row[cfg[:title_key].to_sym] || row[cfg[:title_key]]
            puts "  + #{email} | #{company} | #{title}"
          end
        end
      end

      write_snapshot!(csv_path, snapshot_path) if snapshot_path

      puts "\nDone (#{kind} #{year || "all"}). accepted=#{accepted} rejected=#{rejected} skipped=#{skipped}"
      puts "  CSV:      #{csv_path}"
      puts "  JSONL:    #{jsonl_path}"
      puts "  Rejected: #{rejected_path}"
      puts "  Snapshot: #{snapshot_path}" if snapshot_path

      Result.new(
        accepted: accepted,
        rejected: rejected,
        skipped: skipped,
        csv_path: csv_path,
        jsonl_path: jsonl_path,
        rejected_path: rejected_path,
        snapshot_path: snapshot_path
      )
    end

    private

    def year_range
      start = Time.utc(year, 1, 1)
      finish = Time.utc(year + 1, 1, 1)
      start...finish
    end

    def load_seen_ids(jsonl_path)
      seen = Set.new
      return seen unless File.exist?(jsonl_path)

      File.foreach(jsonl_path) do |line|
        next if line.blank?

        begin
          seen << JSON.parse(line)["message_id"].to_s
        rescue JSON::ParserError
          next
        end
      end
      seen
    end

    def csv_headers(kind)
      case kind
      when :founder
        [
          "Date", "Account", "Person Name", "Email", "Title", "Company", "Stage",
          "Location", "Intent", "Freelance Fit", "Tech Stack", "Confidence", "Summary",
          "Deterministic Reasons", "Labels", "Message ID"
        ]
      when :recruiter
        [
          "Date", "Account", "Recruiter Name", "Recruiter Email", "Recruiter Type",
          "Company", "Role Title", "Seniority", "Comp", "Location", "Tech Stack",
          "Confidence", "Summary", "Deterministic Reasons", "Labels", "Message ID"
        ]
      end
    end

    def build_row(kind, msg, account, candidate, extraction)
      payload = extraction.payload
      triage = msg.triage_record
      labels = (
        Array(msg.remote_labels_data) +
        Array(triage&.suggested_labels_data) +
        Array(triage&.applied_labels_data)
      ).map(&:to_s).uniq.join(", ")

      base = {
        date: msg.received_at&.strftime("%Y-%m-%d"),
        account: account.email,
        confidence: payload["confidence"],
        summary: payload["summary"],
        deterministic_reasons: candidate.deterministic_reasons.join("; "),
        labels: labels,
        message_id: msg.remote_id,
        local_id: msg.id,
        deterministic_score: candidate.deterministic_score,
        model: extraction.model
      }

      case kind
      when :founder
        base.merge(
          person_name: payload["person_name"],
          person_email: payload["person_email"],
          title: payload["title"],
          company: payload["company"],
          stage: payload["company_stage"],
          location: payload["location_signal"],
          intent: payload["outreach_intent"],
          freelance_fit: payload["freelance_fit"],
          tech_stack: payload["tech_stack"].presence || payload["tech_signals"]
        )
      when :recruiter
        base.merge(
          recruiter_name: payload["recruiter_name"],
          recruiter_email: payload["recruiter_email"],
          recruiter_type: payload["recruiter_type"],
          company: payload["company"],
          role_title: payload["role_title"],
          seniority: payload["seniority"],
          comp_signal: payload["comp_signal"],
          location: payload["location_signal"],
          tech_stack: payload["tech_stack"].presence || payload["tech_signals"],
          tech_signals: payload["tech_stack"].presence || payload["tech_signals"]
        )
      end
    end

    def row_values(kind, row)
      case kind
      when :founder
        [
          row[:date], row[:account], row[:person_name], row[:person_email], row[:title],
          row[:company], row[:stage], row[:location], row[:intent], row[:freelance_fit],
          row[:tech_stack], row[:confidence], row[:summary], row[:deterministic_reasons],
          row[:labels], row[:message_id]
        ]
      when :recruiter
        [
          row[:date], row[:account], row[:recruiter_name], row[:recruiter_email], row[:recruiter_type],
          row[:company], row[:role_title], row[:seniority], row[:comp_signal], row[:location],
          row[:tech_stack], row[:confidence], row[:summary], row[:deterministic_reasons],
          row[:labels], row[:message_id]
        ]
      end
    end

    def append_reject(path, msg, account, candidate, stage:, extraction: nil)
      File.open(path, "a") do |f|
        payload = {
          message_id: msg.remote_id,
          local_id: msg.id,
          account: account.email,
          sender: msg.sender,
          subject: msg.subject,
          year: year,
          stage: stage,
          reject_reason: extraction ? extraction.reject_reason : candidate.exclude_reason,
          deterministic_score: candidate.deterministic_score,
          deterministic_reasons: candidate.deterministic_reasons
        }
        payload[:payload] = extraction.payload if extraction
        payload[:model] = extraction.model if extraction
        f.puts(payload.to_json)
      end
    end

    def write_snapshot!(csv_path, snapshot_path)
      FileUtils.cp(csv_path, snapshot_path) if File.exist?(csv_path)
    end
  end
end
