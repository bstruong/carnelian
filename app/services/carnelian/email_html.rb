# frozen_string_literal: true

module Carnelian
  # Sanitize stored email HTML with Rails/Loofah. Does not fetch or write Gmail.
  class EmailHtml
    TAGS = %w[
      a abbr b blockquote br caption code col colgroup div em h1 h2 h3 h4 h5 h6
      hr i img li ol p pre span strong table tbody td tfoot th thead tr u ul
    ].freeze
    ATTRS = %w[
      href src alt title width height style colspan rowspan align valign
      bgcolor color border cellpadding cellspacing
    ].freeze
    DROP_WITH_CONTENT = "script, title, meta, noscript, link, base".freeze

    def self.sanitize(html, show_images: false)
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
      fragment.css("img").each { |img| block_remote_image(img) } unless show_images
      style_tags(styles) + fragment.to_html
    end

    def self.sanitize_css(css)
      css = css.to_s.gsub(%r{/\*.*?\*/}m, "")
      css = css.gsub(/@import\b[^;]*;?/i, "")
      css = css.gsub(/url\s*\(\s*(['"]?)(.*?)\1\s*\)/im) do
        inner = Regexp.last_match(2).to_s.strip
        inner.start_with?("data:") ? "url(#{inner})" : "none"
      end
      css.gsub(/<\/style/i, "")
    end

    def self.style_tags(styles)
      styles.filter_map { |css| "<style>#{css}</style>" if css.present? }.join
    end
    private_class_method :sanitize_css, :style_tags

    def self.block_remote_image(img)
      src = img["src"].to_s
      return if src.start_with?("data:")

      img.remove_attribute("src")
      img["alt"] = img["alt"].presence || "Image blocked"
    end
    private_class_method :block_remote_image
  end
end
