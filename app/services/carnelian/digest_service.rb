# frozen_string_literal: true

require "faraday"

module Carnelian
  class DigestService
    attr_reader :account

    def initialize(account)
      @account = account
    end

    def generate!(since: nil)
      return nil unless truthy?(account.settings_data["digest_enabled"])

      since ||= last_generated_at || 24.hours.ago

      records = account.triage_records
        .joins(:email_message)
        .where("triage_records.created_at >= ?", since)
        .where.not(destination: %w[mute suspect])
        .where.not(category: %w[promotion spam])
        .where(
          "triage_records.action_required = ? OR triage_records.category IN (?)",
          true, %w[shipping receipt application newsletter]
        )
        .includes(:email_message)
        .order("email_messages.received_at DESC", "email_messages.id DESC")

      messages = records.filter_map do |record|
        msg = record.email_message
        next if msg.nil?
        next if record.queue_state == TriageRecord::QUEUE_DISMISSED
        msg
      end.uniq

      return nil if messages.empty?

      delivery = account.digest_deliveries.create!(
        period: "daily",
        generated_at: Time.current,
        status: "ready",
        item_ids_data: messages.map(&:id)
      )

      notify_digest!(delivery)
      delivery
    end

    def self.generate_all!
      EmailAccount.active.filter_map do |account|
        new(account).generate!
      end
    end

    private

    def last_generated_at
      account.digest_deliveries.maximum(:generated_at)
    end

    def notify_digest!(delivery)
      ntfy_url = account.settings_data["ntfy_url"].presence || ENV["NTFY_URL"]
      return if Rails.env.test? || ntfy_url.blank?

      payload = {
        topic: ntfy_url.split("/").last || "carnelian-email",
        title: "Carnelian digest: #{delivery.item_count} deferred messages",
        message: "#{account.name} has #{delivery.item_count} items waiting in Hold/Briefing.",
        priority: 2,
        tags: [ "email", "mailbox_with_mail" ],
        actions: [
          {
            action: "view",
            label: "Open digest",
            url: "#{ENV.fetch('APP_HOST', 'http://127.0.0.1:3000')}/digests/#{delivery.id}"
          }
        ]
      }

      headers = { "Content-Type" => "application/json" }
      token = ENV["NTFY_TOKEN"].presence
      headers["Authorization"] = "Bearer #{token}" if token
      Faraday.post(ntfy_url, payload.to_json, headers)
    rescue StandardError => e
      Rails.logger.error("[Carnelian::DigestService] ntfy failed: #{e.message}")
    end

    def truthy?(value)
      value == true || value.to_s == "true" || value.to_s == "1"
    end
  end
end
