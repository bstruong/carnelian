# frozen_string_literal: true

module Carnelian
  module Gmail
    class Factory
      class << self
        attr_writer :mock_client_instance

        def for(account)
          # MockClient is for tests, explicit provider=mock, and offline mode only.
          # Never fall back to fixture mail in development/production — that seeded
          # synthetic EmailMessage rows into the local DB.
          if use_mock_client?(account)
            @mock_client_instance ||= MockClient.new(account)
          elsif account.refresh_token.present?
            Client.new(account)
          else
            raise ArgumentError,
              "[Carnelian::Gmail::Factory] Account #{account.email} has no Gmail credentials. " \
              "Connect via `bin/rails email:connect_account` — refusing MockClient fallback."
          end
        end

        def use_mock_client?(account)
          Rails.env.test? ||
            account.provider == "mock" ||
            ENV["CARNELIAN_OFFLINE_MODE"] == "true" ||
            ENV["BETA_OFFLINE_MODE"] == "true"
        end

        def reset_mock!
          @mock_client_instance&.reset!
          @mock_client_instance = nil
        end
      end
    end
  end
end
