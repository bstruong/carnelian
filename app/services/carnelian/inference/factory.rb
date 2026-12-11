# frozen_string_literal: true

module Carnelian
  module Inference
    class Factory
      class << self
        attr_writer :mock_client_instance

        def client
          if Rails.env.test? || ENV["CARNELIAN_OFFLINE_MODE"] == "true" || ENV["BETA_OFFLINE_MODE"] == "true"
            mock_client
          elsif live_reachable?
            Client.new
          else
            Rails.logger.warn("[Carnelian::Inference::Factory] Watchtower engine is unreachable; falling back to MockClient")
            mock_client
          end
        end

        def mock_client
          @mock_client_instance ||= MockClient.new
        end

        def reset_mock!
          @mock_client_instance = nil
        end

        # Probe the same URL Client would call — including OPENAI_BASE_URL (e.g. ai.watchtower.local).
        def live_reachable?
          url = URI.parse(Client.resolved_base_url)
          host = url.host
          return false if host.blank?

          port = url.port || (url.scheme == "https" ? 443 : 80)
          socket = Socket.tcp(host, port, connect_timeout: 0.5)
          socket.close
          true
        rescue StandardError
          false
        end
      end
    end
  end
end
