# frozen_string_literal: true

module Carnelian
  # Readable plain-text email: escaped, autolinked, long URLs shown as host.
  class EmailPlain
    def self.render(text)
      escaped = ERB::Util.html_escape(text.to_s)
      linked = ApplicationController.helpers.auto_link(escaped, html: { target: "_blank", rel: "noopener noreferrer" }) do |url|
        shorten(url)
      end
      linked.gsub(/\r\n?/, "\n").gsub("\n", "<br>").html_safe
    end

    def self.shorten(url)
      uri = URI.parse(url)
      url.length > 42 && uri.host.present? ? uri.host : url
    rescue URI::InvalidURIError
      url
    end
    private_class_method :shorten
  end
end
