# frozen_string_literal: true

require "test_helper"

class MissionControlJobsTest < ActionDispatch::IntegrationTest
  setup do
    @previous_user = MissionControl::Jobs.http_basic_auth_user
    @previous_password = MissionControl::Jobs.http_basic_auth_password
    MissionControl::Jobs.http_basic_auth_user = "carnelian"
    MissionControl::Jobs.http_basic_auth_password = "jobs-test-secret"
  end

  teardown do
    MissionControl::Jobs.http_basic_auth_user = @previous_user
    MissionControl::Jobs.http_basic_auth_password = @previous_password
  end

  test "jobs UI requires HTTP basic auth" do
    get "/jobs"
    assert_response :unauthorized
  end

  test "jobs UI accepts configured HTTP basic credentials" do
    get "/jobs", headers: {
      "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(
        "carnelian", "jobs-test-secret"
      )
    }
    assert_includes [ 200, 302 ], response.status
  end

  test "jobs UI rejects wrong credentials" do
    get "/jobs", headers: {
      "HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(
        "carnelian", "wrong"
      )
    }
    assert_response :unauthorized
  end
end
