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

    def self.sanitize(html, show_images: false)
      clean = Rails::HTML5::SafeListSanitizer.new.sanitize(html.to_s, tags: TAGS, attributes: ATTRS)
      fragment = Loofah.fragment(clean)
      fragment.css("a[href]").each do |anchor|
        anchor["target"] = "_blank"
        anchor["rel"] = "noopener noreferrer"
      end
      fragment.css("img").each { |img| block_remote_image(img) } unless show_images
      fragment.to_html
    end

    def self.block_remote_image(img)
      src = img["src"].to_s
      return if src.start_with?("data:")

      img.remove_attribute("src")
      img["alt"] = img["alt"].presence || "Image blocked"
    end
    private_class_method :block_remote_image
  end
end
