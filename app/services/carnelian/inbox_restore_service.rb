# frozen_string_literal: true

require "json"

module Carnelian
  # INBOX restore for left_inbox=true (L3/L11). Apply adds INBOX only.
  class InboxRestoreService
    GOOGLE_SECURITY_SENDERS = %w[
      no-reply@accounts.google.com
      noreply-accounts@google.com
    ].freeze
    CONFIRM_TOKEN = "restore"
    BATCH_SIZE = 50

    Result = Struct.new(
      :candidate_count, :excluded_google_security_count, :already_inbox_count,
      :sample_remote_ids, :artifact_path, :restored_count, :failed_count, :failures,
      keyword_init: true
    )

    def initialize(account, client: nil)
      @account = account
      @client = client
    end

    def dry_run!(artifact_dir: default_artifact_dir)
      candidates, excluded, already = partition_records
      sample_ids = candidates.first(25).map { |r| r.email_message.remote_id }
      path = write_artifact!(
        artifact_dir: artifact_dir, mode: "dry_run",
        candidate_count: candidates.size,
        excluded_google_security_count: excluded.size,
        already_inbox_count: already.size,
        sample_remote_ids: sample_ids
      )
      Result.new(
        candidate_count: candidates.size,
        excluded_google_security_count: excluded.size,
        already_inbox_count: already.size,
        sample_remote_ids: sample_ids,
        artifact_path: path, restored_count: 0, failed_count: 0, failures: []
      )
    end

    def apply!(confirm:, artifact_dir: default_artifact_dir, batch_size: BATCH_SIZE)
      raise ArgumentError, "INBOX restore apply refused (confirm must be #{CONFIRM_TOKEN})" unless confirm.to_s == CONFIRM_TOKEN

      candidates, excluded, already = partition_records
      restored = 0
      failures = []
      candidates.each_slice(batch_size) do |batch|
        begin
          gmail.batch_add_inbox(batch.map { |r| r.email_message.remote_id })
          batch.each { |record| mark_restored!(record) }
          restored += batch.size
        rescue StandardError => e
          batch.each do |record|
            rid = record.email_message.remote_id
            begin
              gmail.batch_add_inbox([ rid ])
              mark_restored!(record)
              restored += 1
            rescue StandardError => err
              failures << { remote_id: rid, error: err.class.name, message: err.message.to_s.truncate(200) }
            end
          end
          Rails.logger.warn("[carnelian.inbox_restore] batch failed account=#{@account.id}: #{e.class}")
        end
      end

      path = write_artifact!(
        artifact_dir: artifact_dir, mode: "apply",
        candidate_count: candidates.size,
        excluded_google_security_count: excluded.size,
        already_inbox_count: already.size,
        sample_remote_ids: candidates.first(25).map { |r| r.email_message.remote_id },
        restored_count: restored, failed_count: failures.size, failures: failures
      )
      Result.new(
        candidate_count: candidates.size,
        excluded_google_security_count: excluded.size,
        already_inbox_count: already.size,
        sample_remote_ids: candidates.first(25).map { |r| r.email_message.remote_id },
        artifact_path: path, restored_count: restored, failed_count: failures.size, failures: failures
      )
    end

    private

    def gmail
      @client ||= @account.client
    end

    def mark_restored!(record)
      message = record.email_message
      message.update!(remote_labels_data: (Array(message.remote_labels_data) + [ "INBOX" ]).uniq)
      record.update!(left_inbox: false)
    end

    def partition_records
      candidates = []
      excluded = []
      already = []
      @account.triage_records.where(left_inbox: true).includes(:email_message).find_each do |record|
        message = record.email_message
        next unless message
        if google_security_sender?(message.sender)
          excluded << record
        elsif message.remote_labels_data.include?("INBOX")
          already << record
        else
          candidates << record
        end
      end
      [ candidates, excluded, already ]
    end

    def google_security_sender?(sender)
      GOOGLE_SECURITY_SENDERS.include?(SenderRule.extract_address(sender).to_s.downcase)
    end

    def default_artifact_dir
      Pathname(ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts")))
    end

    def write_artifact!(artifact_dir:, mode:, candidate_count:, excluded_google_security_count:, already_inbox_count:, sample_remote_ids:, restored_count: 0, failed_count: 0, failures: [])
      dir = Pathname(artifact_dir)
      dir.mkpath
      path = dir.join("inbox_restore_#{mode}_account_#{@account.id}_#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}.json")
      path.write(JSON.pretty_generate(
        mode: mode,
        account_id: @account.id,
        candidate_count: candidate_count,
        excluded_google_security_count: excluded_google_security_count,
        already_inbox_count: already_inbox_count,
        sample_remote_ids: sample_remote_ids,
        restored_count: restored_count,
        failed_count: failed_count,
        failures: failures
      ))
      path.to_s
    end
  end
end
