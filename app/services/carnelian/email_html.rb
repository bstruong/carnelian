# frozen_string_literal: true

module Carnelian
  # Sanitize stored email HTML with Rails/Loofah. Does not fetch or write Gmail.
  class EmailHtml
    TAGS = %w[
      a abbr b blockquote br caption code col colgroup div em h1 h2 h3 h4 h5 h6
      hr i img li ol p pre span strong table tbody td tfoot th thead tr u ul
    ].freeze
    ATTRS = %w[
      href src srcset alt title width height style colspan rowspan align valign
      bgcolor color border cellpadding cellspacing
    ].freeze
    DROP_WITH_CONTENT = "script, title, meta, noscript, link, base".freeze

    def self.sanitize(html)
      fragment = Loofah.fragment(html.to_s)
      fragment.css(DROP_WITH_CONTENT).each(&:remove)
      styles = fragment.css("style").map { |node| sanitize_css(node.content) }
      fragment.css("style, head").each(&:remove)

      clean = Rails::HTML5::SafeListSanitizer.new.sanitize(fragment.to_html, tags: TAGS, attributes: ATTRS)
      fragment = Loofah.fragment(clean)
      fragment.css("[style]").each { |node| node["style"] = sanitize_css(node["style"]) }
      fragment.css("a[href]").each do |anchor|
        anchor["target"] = "_blank"
        anchor["rel"] = "noopener noreferrer"
      end
      fragment.css("img").each { |img| rewrite_image(img) }
      style_tags(styles) + fragment.to_html
    end

    def self.sanitize_css(css)
      css = css.to_s.gsub(%r{/\*.*?\*/}m, "")
      css = css.gsub(/@import\b[^;]*;?/i, "")
      css = css.gsub(/url\s*\(\s*(['"]?)(.*?)\1\s*\)/im) do
        proxied = proxy_url(Regexp.last_match(2).to_s.strip)
        proxied ? "url(#{proxied})" : "none"
      end
      css.gsub(/<\/style/i, "")
    end

    def self.style_tags(styles)
      styles.filter_map { |css| "<style>#{css}</style>" if css.present? }.join
    end
    private_class_method :sanitize_css, :style_tags

    def self.rewrite_image(img)
      if tracking_pixel?(img)
        img.remove
        return
      end

      src = proxy_url(img["src"])
      src ? img["src"] = src : img.remove_attribute("src")
      img["srcset"] = rewrite_srcset(img["srcset"]) if img["srcset"].present?
    end
    private_class_method :rewrite_image

    def self.tracking_pixel?(img)
      %w[width height].any? { |attr| img[attr].to_s.strip.match?(/\A[01](px)?\z/i) }
    end
    private_class_method :tracking_pixel?

    def self.rewrite_srcset(srcset)
      srcset.to_s.split(",").filter_map do |candidate|
        url, descriptor = candidate.strip.split(/\s+/, 2)
        proxied = proxy_url(url)
        next unless proxied

        [ proxied, descriptor ].compact.join(" ")
      end.join(", ")
    end
    private_class_method :rewrite_srcset

    def self.proxy_url(url)
      url = url.to_s.strip
      return url if url.start_with?("data:")
      return unless url.match?(/\Ahttps?:\/\//i)

      Rails.application.routes.url_helpers.email_image_proxy_path(token: EmailImage.sign(url))
    end
    private_class_method :proxy_url
  end
end
