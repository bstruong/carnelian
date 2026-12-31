# frozen_string_literal: true

require "test_helper"

class EmailImageTest < ActiveSupport::TestCase
  teardown { Carnelian::EmailImage.http = nil }

  def test_signs_and_verifies_http_urls_with_the_app_secret
    token = Carnelian::EmailImage.sign("https://cdn.example/logo.png")

    assert_equal "https://cdn.example/logo.png", Carnelian::EmailImage.verify(token)
    assert_nil Carnelian::EmailImage.verify("tampered")
    assert_nil Carnelian::EmailImage.verify(Carnelian::EmailImage.sign("javascript:alert(1)"))
  end

  def test_fetch_returns_an_allowlisted_image_and_rejects_svg_or_tiny_bodies
    png = "\x89PNG".b + ("x" * 200)
    Carnelian::EmailImage.http = ->(_url) { fake_response("image/png", png) }
    result = Carnelian::EmailImage.fetch("https://cdn.example/logo.png")
    assert_equal "image/png", result.type
    assert_equal png, result.body

    Carnelian::EmailImage.http = ->(_url) { fake_response("image/svg+xml", "<svg></svg>" + ("x" * 200)) }
    assert_nil Carnelian::EmailImage.fetch("https://cdn.example/logo.svg")

    Carnelian::EmailImage.http = ->(_url) { fake_response("image/gif", "GIF89a") }
    assert_nil Carnelian::EmailImage.fetch("https://cdn.example/pixel.gif")
  end

  def test_fetch_blocks_loopback_and_cgnat_addresses
    assert_nil Carnelian::EmailImage.fetch("http://127.0.0.1/pixel.gif")
    assert_nil Carnelian::EmailImage.fetch("http://100.64.0.1/pixel.gif")
    assert_nil Carnelian::EmailImage.fetch("file:///etc/passwd")
  end

  def test_fetch_does_not_cache_a_failed_download
    previous = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    calls = 0
    png = "\x89PNG".b + ("x" * 200)
    Carnelian::EmailImage.http = lambda do |_url|
      calls += 1
      calls == 1 ? fake_response("image/svg+xml", "<svg></svg>" + ("x" * 200)) : fake_response("image/png", png)
    end

    assert_nil Carnelian::EmailImage.fetch("https://cdn.example/logo.png")
    assert_equal png, Carnelian::EmailImage.fetch("https://cdn.example/logo.png").body
  ensure
    Rails.cache = previous
  end

  private

  def fake_response(type, body)
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response["content-type"] = type
    response.instance_variable_set(:@body, body)
    response.instance_variable_set(:@read, true)
    response
  end
end
