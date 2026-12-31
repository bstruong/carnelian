# frozen_string_literal: true

require "test_helper"

class EmailHtmlTest < ActiveSupport::TestCase
  def test_strips_scripts_forms_iframes_and_event_handlers
    html = Carnelian::EmailHtml.sanitize(
      %(<p onclick="alert(1)">Hi</p><script>alert(1)</script><form action="/x"></form><iframe src="https://evil.example"></iframe>)
    )

    assert_includes html, "Hi"
    assert_not_includes html, "alert(1)"
    assert_no_match(/script|onclick|form|iframe/i, html)
  end

  def test_removes_script_and_ld_json_contents_and_preserves_safe_style
    raw = <<~HTML
      <html><head>
        <title>Hidden inbox title</title>
        <meta name="viewport" content="width=device-width">
        <style>
          @media (max-width: 512px) { .job { font-family: Arial, sans-serif; } }
          @import url("https://tracker.example/mail.css");
          .hero { background: url("https://tracker.example/bg.png"); }
        </style>
        <script type="application/ld+json">{"@type":"EmailMessage","name":"Browse jobs"}</script>
      </head><body><p>Hi Brian</p></body></html>
    HTML

    html = Carnelian::EmailHtml.sanitize(raw)

    assert_includes html, "Hi Brian"
    assert_includes html, "<style>"
    assert_includes html, "@media (max-width: 512px)"
    assert_includes html, "font-family: Arial, sans-serif"
    assert_not_includes html, "Browse jobs"
    assert_not_includes html, "Hidden inbox title"
    assert_not_includes html, "tracker.example"
    assert_not_includes html.downcase, "<script"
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
