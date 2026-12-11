# frozen_string_literal: true

require "google/apis/errors"

module Carnelian
  # Date-range Gmail pull that pages with after:/before:, persists messages
  # idempotently, and triages through the existing JARVIS enrichment path.
  # Does not advance EmailAccount#sync_cursor so incremental sync stays intact.
  class GmailBackfillService
    BATCH_SIZE = 40
    QUOTA_MAX_ATTEMPTS = 10
    QUOTA_BASE_SLEEP = 60
    PAGES_PER_JOB = 5

    attr_reader :backfill

    def self.gmail_query(start_on:, end_on: nil)
      start_on = Date.parse(start_on.to_s) unless start_on.is_a?(Date)
      parts = [ "after:#{start_on.strftime("%Y/%m/%d")}" ]
      if end_on.present?
        end_on = Date.parse(end_on.to_s) unless end_on.is_a?(Date)
        # Gmail before: is exclusive — use the day after end_on for inclusive ranges.
        parts << "before:#{(end_on + 1).strftime("%Y/%m/%d")}"
      end
      parts.join(" ")
    end

    def self.enqueue!(accounts:, start_on:, end_on: nil, schedule: true)
      GmailBackfill.expire_stale!
      Array(accounts).map do |account|
        raise ArgumentError, "account inactive: #{account.email}" unless account.active?
        if account.gmail_backfills.in_progress.exists?
          raise ArgumentError, "backfill already running for #{account.email}"
        end

        backfill = GmailBackfill.create!(
          email_account: account,
          start_on: start_on,
          end_on: end_on.presence,
          status: GmailBackfill::STATUS_QUEUED
        )
        GmailBackfillJob.perform_later(backfill.id) if schedule
        backfill
      end
    end

    def initialize(backfill)
      @backfill = backfill
    end

    # Returns :continue when more pages remain (caller should re-enqueue),
    # :done when the range is exhausted.
    def run_pages!(max_pages: PAGES_PER_JOB)
      account = backfill.email_account
      raise ArgumentError, "account inactive" unless account.active?

      backfill.mark_started!
      pages = 0
      page_token = backfill.page_token

      while pages < max_pages
        raw_messages, next_token = with_gmail_retry do
          fetch_page(account, page_token: page_token)
        end

        if raw_messages.empty?
          backfill.update!(page_token: nil)
          backfill.mark_completed!
          return :done
        end

        stats = persist_and_triage!(account, raw_messages)
        pages += 1
        page_token = next_token
        backfill.update!(
          page_token: page_token,
          fetched_count: backfill.fetched_count + stats[:fetched],
          new_count: backfill.new_count + stats[:new],
          skipped_count: backfill.skipped_count + stats[:skipped],
          error_count: backfill.error_count + stats[:errors],
          triaged_count: backfill.triaged_count + stats[:triaged]
        )

        if page_token.blank?
          backfill.mark_completed!
          return :done
        end
      end

      :continue
    end

    private

    def fetch_page(account, page_token:)
      client = account.client
      query = backfill.gmail_query
      unless client.respond_to?(:fetch_messages_page)
        messages = client.fetch_messages(limit: BATCH_SIZE, query: query, page_token: page_token)
        return [ messages, nil ]
      end

      client.fetch_messages_page(limit: BATCH_SIZE, query: query, page_token: page_token)
    end

    def persist_and_triage!(account, raw_messages)
      saved = []
      new_count = 0
      skipped = 0
      errors = 0

      raw_messages.each do |raw|
        attrs = raw.is_a?(Hash) ? raw : raw
        remote_id = attrs[:remote_id] || attrs["remote_id"]
        if remote_id.blank?
          errors += 1
          next
        end

        msg = account.email_messages.find_or_initialize_by(remote_id: remote_id)
        was_new = msg.new_record?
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
        if was_new
          new_count += 1
        else
          skipped += 1
        end
      rescue StandardError => e
        errors += 1
        Rails.logger.warn(
          "[Carnelian::GmailBackfillService] persist failed account=#{account.id} " \
          "remote_id=#{remote_id}: #{e.class}: #{e.message}"
        )
      end

      # Observability only — never touch sync_cursor (YearlyLeadPipeline pattern).
      account.update!(last_synced_at: Time.current)

      triaged = triage_saved!(saved)
      {
        fetched: saved.size,
        new: new_count,
        skipped: skipped,
        errors: errors,
        triaged: triaged
      }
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
        sleep_for = 0 if Rails.env.test?
        Rails.logger.info(
          "[Carnelian::GmailBackfillService] Gmail quota hit attempt=#{attempt}; sleeping #{sleep_for}s"
        )
        sleep sleep_for if sleep_for.positive?
        retry
      end
    end
  end
end
