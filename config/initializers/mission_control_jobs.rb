# frozen_string_literal: true

# Mission Control HTTP Basic. Prefer dedicated env; fall back to CARNELIAN_MCP_TOKEN
# so /jobs is not open on the Tailscale URL without a secret already used by the app.
# Without user+password, Mission Control returns 401 (gem default).
Rails.application.config.after_initialize do
  user = ENV["MISSION_CONTROL_HTTP_BASIC_USER"].presence || "carnelian"
  password = ENV["MISSION_CONTROL_HTTP_BASIC_PASSWORD"].presence || ENV["CARNELIAN_MCP_TOKEN"].presence

  MissionControl::Jobs.http_basic_auth_user = user if password.present?
  MissionControl::Jobs.http_basic_auth_password = password if password.present?
end
