# frozen_string_literal: true

require "test_helper"

class EmailImagesControllerTest < ActionDispatch::IntegrationTest
  teardown { Carnelian::EmailImage.http = nil }

  def test_proxy_serves_a_signed_image_with_nosniff_and_csp
    png = "\x89PNG".b + ("x" * 200)
    Carnelian::EmailImage.http = ->(_url) { fake_png(png) }
    token = Carnelian::EmailImage.sign("https://cdn.example/logo.png")

    get email_image_proxy_path(token: token)

    assert_response :success
    assert_equal "image/png", response.media_type
    assert_equal png, response.body
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_equal "default-src 'none'", response.headers["Content-Security-Policy"]
  end

  def test_proxy_rejects_an_unsigned_or_tampered_token
    Carnelian::EmailImage.http = ->(_url) { flunk "must not fetch" }

    get email_image_proxy_path(token: "nope")
    assert_response :not_found

    get email_image_proxy_path(url: "https://cdn.example/logo.png")
    assert_response :not_found
  end

  private

  def fake_png(body)
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response["content-type"] = "image/png"
    response.instance_variable_set(:@body, body)
    response.instance_variable_set(:@read, true)
    response
  end
end
