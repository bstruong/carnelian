# frozen_string_literal: true

require "faraday"

module Carnelian
  module Monitoring
    # Optional Uptime Kuma Push monitor ping. No-op when UPTIME_KUMA_PUSH_URL_SYNC
    # is unset; never raises into the calling job.
    class UptimeKumaHeartbeat
      TIMEOUT_SECONDS = 3

      class << self
        attr_accessor :sent_pings

        def ping_sync!
          @sent_pings ||= []
          url = ENV["UPTIME_KUMA_PUSH_URL_SYNC"].presence
          return if url.blank?

          @sent_pings << { url: url, at: Time.current }
          return true if Rails.env.test?

          Faraday.get(url) do |req|
            req.options.open_timeout = TIMEOUT_SECONDS
            req.options.timeout = TIMEOUT_SECONDS
          end
          true
        rescue StandardError => e
          Rails.logger.warn("[Carnelian::UptimeKumaHeartbeat] ping failed: #{e.class}: #{e.message}")
          false
        end
      end
    end
  end
end
