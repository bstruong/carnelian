# frozen_string_literal: true

module Carnelian
  # Read-only Gmail fetch for messages stored before HTML was saved. Never writes Gmail.
  class EmailHtmlHydrator
    def self.call(message)
      return message if message.body_html.present? || message.body_html == ""

      client = message.email_account.client
      raw = fetch(client, message.remote_id)
      return message if raw.blank?

      html = raw[:body_html] || raw["body_html"]
      plain = raw[:body_plain] || raw["body_plain"]
      message.update!(
        body_html: html.to_s,
        body_plain: message.body_plain.presence || plain
      )
      message
    rescue StandardError => e
      Rails.logger.warn("[carnelian.email_html] hydrate failed id=#{message.id}: #{e.class}")
      message
    end

    def self.fetch(client, remote_id)
      if client.respond_to?(:fetch_message)
        client.fetch_message(remote_id)
      elsif client.respond_to?(:fetch_full_message)
        client.fetch_full_message(remote_id)
      end
    end
    private_class_method :fetch
  end
end
