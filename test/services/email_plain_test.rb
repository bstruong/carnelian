# frozen_string_literal: true

require "test_helper"

class EmailPlainTest < ActiveSupport::TestCase
  def test_preserves_line_breaks_and_escapes_html
    html = Carnelian::EmailPlain.render("Hello\n<script>alert(1)</script>")

    assert_includes html, "Hello<br>"
    assert_includes html, "&lt;script&gt;"
    assert_predicate html, :html_safe?
    assert_not_includes html.downcase, "<script"
  end

  def test_autolinks_urls_and_shortens_long_ones_to_the_host
    long = "https://www.example.com/comm/redirect/?token=abcdefghijklmnopqrstuvwxyz012345"
    html = Carnelian::EmailPlain.render("View #{long}")

    assert_includes html, %(href="#{long}")
    assert_includes html, ">www.example.com</a>"
    assert_includes html, 'rel="noopener noreferrer"'
    assert_no_match(/token=/, html.sub(long, ""))
  end
end
