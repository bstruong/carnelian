# frozen_string_literal: true

require "ssrf_filter"

module Carnelian
  class EmailImage
    MAX_BYTES = 5 * 1024 * 1024
    TINY_BYTES = 128
    TYPES = %w[image/jpeg image/png image/gif image/webp].freeze
    PURPOSE = "carnelian-email-image"
    Result = Data.define(:body, :type)

    class << self
      attr_accessor :http
    end

    def self.sign(url)
      verifier.generate(url.to_s, purpose: PURPOSE)
    end

    def self.verify(token)
      url = verifier.verify(token.to_s, purpose: PURPOSE)
      url if http_url?(url)
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      nil
    end

    def self.fetch(url)
      return unless http_url?(url)

      key = cache_key(url)
      cached = Rails.cache.read(key)
      return cached if cached

      result = download(url)
      Rails.cache.write(key, result, expires_in: 1.hour) if result
      result
    rescue SsrfFilter::Error, URI::InvalidURIError, Timeout::Error, SocketError
      nil
    end

    def self.download(url)
      response = (http || method(:ssrf_get)).call(url)
      return unless response.is_a?(Net::HTTPSuccess)

      type = response["content-type"].to_s.split(";", 2).first.to_s.strip.downcase
      return unless TYPES.include?(type)
      return if response["content-length"].to_i > MAX_BYTES
      body = response.body.to_s
      return if body.bytesize > MAX_BYTES || body.bytesize < TINY_BYTES

      Result.new(body:, type:)
    end
    private_class_method :download

    def self.ssrf_get(url)
      SsrfFilter.get(
        url,
        max_redirects: 3,
        headers: { "User-Agent" => "CarnelianImageProxy/1.0", "Accept" => TYPES.join(",") },
        http_options: { open_timeout: 3, read_timeout: 5 }
      )
    end
    private_class_method :ssrf_get

    def self.http_url?(url)
      uri = URI.parse(url.to_s)
      uri.is_a?(URI::HTTP) && uri.host.present?
    rescue URI::InvalidURIError
      false
    end
    private_class_method :http_url?

    def self.cache_key(url)
      [ "email-image", Digest::SHA256.hexdigest(url.to_s) ]
    end
    private_class_method :cache_key

    def self.verifier
      Rails.application.message_verifier(PURPOSE)
    end
    private_class_method :verifier
  end
end
