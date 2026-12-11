# frozen_string_literal: true

module Carnelian
  # Homelab yearly pipeline: backfill one calendar year for each account, then
  # run founder + recruiter Watchtower exports for that year, emit updated list
  # snapshots, then the caller advances to the next year.
  class YearlyLeadPipeline
    DEFAULT_LIMIT = 80
    BATCH_SIZE = 40
    QUOTA_MAX_ATTEMPTS = 10
    QUOTA_BASE_SLEEP = 60

    attr_reader :year, :model, :accounts, :limit, :pause_seconds, :artifact_dir

    def initialize(year:, model: "gemma4-4b", accounts: nil, limit: DEFAULT_LIMIT, pause_seconds: nil, artifact_dir: nil)
      @year = year.to_i
      @model = model
      @accounts = accounts || EmailAccount.active.order(:id).to_a
      @limit = limit
      @pause_seconds = pause_seconds.nil? ? (Rails.env.test? ? 0 : 20) : pause_seconds
      @artifact_dir = artifact_dir
    end

    def gmail_query
      "after:#{year}/01/01 before:#{year + 1}/01/01"
    end

    def run!
      $stdout.sync = true
      puts "\n" + ("#" * 70)
      puts "  YEARLY LEAD PIPELINE — #{year}"
      puts "  Query: #{gmail_query}"
      puts "  Model: #{model}"
      puts ("#" * 70)

      backfill_year!
      founder = export_kind!(:founder)
      recruiter = export_kind!(:recruiter)

      {
        year: year,
        query: gmail_query,
        founder: founder,
        recruiter: recruiter
      }
    end

    private

    def backfill_year!
      accounts.each do |account|
        puts "\nBackfilling #{account.email} for #{year} (limit=#{limit}, batch=#{BATCH_SIZE})..."
        synced_total = 0
        triage_total = 0
        page_token = nil

        begin
          while synced_total < limit
            batch = [ BATCH_SIZE, limit - synced_total ].min
            raw_messages, page_token = with_gmail_retry do
              fetch_page(account, limit: batch, page_token: page_token)
            end
            break if raw_messages.empty?

            saved = persist_raw!(account, raw_messages)
            synced_total += saved.size
            triage_total += triage_saved!(saved)
            puts "  synced_batch=#{saved.size} cumulative=#{synced_total} triage=#{triage_total}"
            break if page_token.blank?
          end
          puts "  done synced=#{synced_total} triaged=#{triage_total}"
        rescue StandardError => e
          puts "  ERROR #{e.class}: #{e.message}"
        end
        sleep pause_seconds if pause_seconds.positive?
      end
    end

    def fetch_page(account, limit:, page_token:)
      client = account.client
      unless client.respond_to?(:fetch_messages_page)
        messages = client.fetch_messages(limit: limit, query: gmail_query, page_token: page_token)
        return [ messages, nil ]
      end

      client.fetch_messages_page(limit: limit, query: gmail_query, page_token: page_token)
    end

    def persist_raw!(account, raw_messages)
      saved = []
      EmailMessage.transaction do
        raw_messages.each do |raw|
          attrs = raw.is_a?(Hash) ? raw : raw
          remote_id = attrs[:remote_id] || attrs["remote_id"]
          next if remote_id.blank?

          msg = account.email_messages.find_or_initialize_by(remote_id: remote_id)
          msg.assign_attributes(
            thread_id: attrs[:thread_id] || attrs["thread_id"],
            sender: attrs[:sender] || attrs["sender"],
            recipient: attrs[:recipient] || attrs["recipient"],
            subject: attrs[:subject] || attrs["subject"],
            snippet: attrs[:snippet] || attrs["snippet"],
            body_plain: attrs[:body_plain] || attrs["body_plain"],
            body_html: attrs[:body_html] || attrs["body_html"],
            received_at: attrs[:received_at] || attrs["received_at"],
            raw_headers_data: attrs[:raw_headers] || attrs["raw_headers"] || {},
            remote_labels_data: attrs[:remote_labels] || attrs["remote_labels"] || []
          )
          msg.save!
          saved << msg
        end
        account.update!(last_synced_at: Time.current)
      end
      saved
    end

    def triage_saved!(messages)
      count = 0
      messages.each do |msg|
        stale = msg.triage_record.nil? ||
          msg.triage_record.classification_version != Carnelian::TriageService::CLASSIFICATION_VERSION
        next unless stale

        Carnelian::TriageService.new(msg).triage!
        count += 1
      end
      count
    end

    def with_gmail_retry
      attempt = 0
      begin
        attempt += 1
        yield
      rescue Google::Apis::ClientError => e
        quota = e.message.to_s.match?(/quota|rate limit|user-rate/i)
        raise unless quota && attempt < QUOTA_MAX_ATTEMPTS

        sleep_for = QUOTA_BASE_SLEEP * attempt
        sleep_for = 5 if Rails.env.test?
        puts "  Gmail quota hit (attempt #{attempt}/#{QUOTA_MAX_ATTEMPTS}); sleeping #{sleep_for}s..."
        sleep sleep_for
        retry
      end
    end

    def export_kind!(kind)
      Carnelian::LeadExport.new(
        kind: kind,
        accounts: accounts,
        model: model,
        year: year,
        artifact_dir: artifact_dir
      ).run!
    end
  end
end
