# frozen_string_literal: true

require "test_helper"

class EmailHtmlTest < ActiveSupport::TestCase
  def test_strips_scripts_forms_iframes_and_event_handlers
    html = Carnelian::EmailHtml.sanitize(
      %(<p onclick="alert(1)">Hi</p><script>alert(1)</script><form action="/x"></form><iframe src="https://evil.example"></iframe>)
    )

    assert_includes html, "Hi"
    assert_no_match(/script|onclick|form|iframe/i, html)
  end

  def test_keeps_tables_and_opens_links_in_a_new_tab
    html = Carnelian::EmailHtml.sanitize(%(<table><tr><td><a href="https://example.com/path">Open</a></td></tr></table>))

    assert_includes html, "<table>"
    assert_includes html, 'href="https://example.com/path"'
    assert_includes html, 'target="_blank"'
    assert_includes html, 'rel="noopener noreferrer"'
  end

  def test_blocks_remote_images_unless_show_images_is_set
    raw = %(<p><img src="https://tracker.example/pixel.gif" alt="logo"></p>)

    blocked = Carnelian::EmailHtml.sanitize(raw)
    shown = Carnelian::EmailHtml.sanitize(raw, show_images: true)

    assert_no_match(/tracker\.example/, blocked)
    assert_includes blocked, "logo"
    assert_includes shown, "https://tracker.example/pixel.gif"
  end
end
