module ApplicationHelper
  # Decode HTML entities from Gmail snippets / previews into plain text.
  # Callers must still escape for HTML (ERB <%= %> or sanitize helpers) — this
  # never marks the result html_safe, so XSS from raw tags remains blocked.
  def plain_preview(text)
    CGI.unescapeHTML(text.to_s)
  end

  def email_html_document(html, show_images: false)
    body = Carnelian::EmailHtml.sanitize(html, show_images: show_images)
    img = show_images ? "data: https: http:" : "data:"
    <<~HTML
      <!DOCTYPE html><html><head><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src #{img}; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
      <style>html,body{margin:0;background:#fff;color:#111;font:16px/1.5 sans-serif;}img{max-width:100%;height:auto;}a{color:#0b57d0;}</style>
      </head><body>#{body}</body></html>
    HTML
  end

  # Inline Lucide-style icon set (stroke icons, 24x24 viewBox). Kept inline so the
  # PWA works fully offline with no icon-font or CDN dependency.
  ICONS = {
    gem: '<path d="M6 3h12l4 6-10 13L2 9Z"/><path d="M11 3 8 9l4 13 4-13-3-6"/><path d="M2 9h20"/>',
    inbox: '<polyline points="22 12 16 12 14 15 10 15 8 12 2 12"/><path d="M5.45 5.11 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11z"/>',
    layers: '<path d="m12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83Z"/><path d="m22 17.65-9.17 4.16a2 2 0 0 1-1.66 0L2 17.65"/><path d="m22 12.65-9.17 4.16a2 2 0 0 1-1.66 0L2 12.65"/>',
    settings: '<line x1="21" x2="14" y1="4" y2="4"/><line x1="10" x2="3" y1="4" y2="4"/><line x1="21" x2="12" y1="12" y2="12"/><line x1="8" x2="3" y1="12" y2="12"/><line x1="21" x2="16" y1="20" y2="20"/><line x1="12" x2="3" y1="20" y2="20"/><line x1="14" x2="14" y1="2" y2="6"/><line x1="8" x2="8" y1="10" y2="14"/><line x1="16" x2="16" y1="18" y2="22"/>',
    refresh: '<path d="M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16"/><path d="M8 16H3v5"/>',
    check: '<path d="M20 6 9 17l-5-5"/>',
    x: '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
    tag: '<path d="M12.586 2.586A2 2 0 0 0 11.172 2H4a2 2 0 0 0-2 2v7.172a2 2 0 0 0 .586 1.414l8.704 8.704a2.426 2.426 0 0 0 3.42 0l6.58-6.58a2.426 2.426 0 0 0 0-3.42z"/><circle cx="7.5" cy="7.5" r=".5" fill="currentColor"/>',
    sparkles: '<path d="M9.937 15.5A2 2 0 0 0 8.5 14.063l-6.135-1.582a.5.5 0 0 1 0-.962L8.5 9.936A2 2 0 0 0 9.937 8.5l1.582-6.135a.5.5 0 0 1 .963 0L14.063 8.5A2 2 0 0 0 15.5 9.937l6.135 1.581a.5.5 0 0 1 0 .964L15.5 14.063a2 2 0 0 0-1.437 1.437l-1.582 6.135a.5.5 0 0 1-.963 0z"/>',
    shield_alert: '<path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"/><path d="M12 8v4"/><path d="M12 16h.01"/>',
    list_checks: '<path d="m3 17 2 2 4-4"/><path d="m3 7 2 2 4-4"/><path d="M13 6h8"/><path d="M13 12h8"/><path d="M13 18h8"/>',
    pencil: '<path d="M21.174 6.812a1 1 0 0 0-3.986-3.987L3.842 16.174a2 2 0 0 0-.5.83l-1.321 4.352a.5.5 0 0 0 .623.622l4.353-1.32a2 2 0 0 0 .83-.497z"/><path d="m15 5 4 4"/>',
    users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>',
    arrow_left: '<path d="m12 19-7-7 7-7"/><path d="M19 12H5"/>',
    clock: '<circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/>',
    circle_check: '<circle cx="12" cy="12" r="10"/><path d="m9 12 2 2 4-4"/>',
    bot: '<path d="M12 8V4H8"/><rect width="16" height="12" x="4" y="8" rx="2"/><path d="M2 14h2"/><path d="M20 14h2"/><path d="M15 13v2"/><path d="M9 13v2"/>',
    history: '<path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l4 2"/>',
    chevron_down: '<path d="m6 9 6 6 6-6"/>',
    chevron_right: '<path d="m9 18 6-6-6-6"/>',
    mail: '<rect width="20" height="16" x="2" y="4" rx="2"/><path d="m22 7-8.97 5.7a1.94 1.94 0 0 1-2.06 0L2 7"/>',
    home: '<path d="m3 11 9-8 9 8"/><path d="M5 10v10h14V10"/><path d="M9 20v-6h6v6"/>',
    sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.42 1.42"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/>',
    tray: '<path d="M4 4h16v16H4z"/><path d="M4 14h4l2 3h4l2-3h4"/>',
    newspaper: '<path d="M4 22h16a2 2 0 0 0 2-2V4H6v16a2 2 0 0 1-4 0V6h4"/><path d="M10 8h8"/><path d="M10 12h8"/><path d="M10 16h4"/>',
    receipt: '<path d="M4 2v20l2-1 2 1 2-1 2 1 2-1 2 1 2-1 2 1V2l-2 1-2-1-2 1-2-1-2 1-2-1-2 1Z"/><path d="M16 8h-6"/><path d="M16 12h-6"/><path d="M13 16h-3"/>',
    truck: '<path d="M10 17h4V5H2v12h3"/><path d="M14 9h4l4 4v4h-3"/><circle cx="7.5" cy="17.5" r="2.5"/><circle cx="16.5" cy="17.5" r="2.5"/>',
    briefcase: '<path d="M16 20V4a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v16"/><rect width="20" height="14" x="2" y="6" rx="2"/>',
    activity: '<path d="M22 12h-2.48a2 2 0 0 0-1.93 1.46l-2.35 8.36a.25.25 0 0 1-.48 0L9.24 2.18a.25.25 0 0 0-.48 0l-2.35 8.36A2 2 0 0 1 4.49 12H2"/>'
  }.freeze

  AVATAR_HUES = 6

  def icon(name, size: 16, css: nil)
    paths = ICONS.fetch(name.to_sym)
    tag.svg(
      paths.html_safe, # static constant markup, never user input
      xmlns: "http://www.w3.org/2000/svg", width: size, height: size, viewBox: "0 0 24 24",
      fill: "none", stroke: "currentColor", "stroke-width": 2, "stroke-linecap": "round",
      "stroke-linejoin": "round", class: [ "icon", css ].compact.join(" "), "aria-hidden": true
    )
  end

  # Deterministic coloured initial avatar for an email account.
  def account_avatar(account, size: :md)
    initial = account.name.to_s.strip.first&.upcase || "?"
    tag.span(initial, class: "avatar avatar-#{size} avatar-hue-#{account.id.to_i % AVATAR_HUES}", title: account.email)
  end

  # Parses "Jane Doe <jane@x.com>" or "jane@x.com" into a friendly display name.
  def sender_name(sender)
    return "Unknown sender" if sender.blank?

    if (match = sender.match(/\A\s*"?([^"<]+?)"?\s*<[^>]+>\s*\z/))
      match[1]
    else
      sender.split("@").first
    end
  end

  def sender_address(sender)
    return "" if sender.blank?

    sender[/<([^>]+)>/, 1] || sender
  end

  def sender_avatar(sender)
    name = sender_name(sender)
    hue = name.to_s.bytes.sum % AVATAR_HUES
    tag.span(name.first.to_s.upcase.presence || "?", class: "avatar avatar-md avatar-sender avatar-hue-#{hue}")
  end

  def urgency_badge(urgency)
    return "".html_safe if urgency.blank?

    tag.span(urgency, class: "urgency-badge urgency-#{urgency.downcase}", title: "Priority #{urgency}")
  end

  def short_time_ago(time)
    return "never" if time.blank?

    seconds = (Time.current - time).to_i
    if seconds < 60 then "just now"
    elsif seconds < 3600 then "#{seconds / 60}m ago"
    elsif seconds < 86_400 then "#{seconds / 3600}h ago"
    elsif seconds < 7 * 86_400 then "#{seconds / 86_400}d ago"
    else time.strftime("%b %-d")
    end
  end

  def account_sync_status_label(account)
    case account.last_sync_status
    when EmailAccount::SYNC_STATUS_QUEUED then "Queued"
    when EmailAccount::SYNC_STATUS_RUNNING then "Syncing"
    when EmailAccount::SYNC_STATUS_OK then "OK"
    when EmailAccount::SYNC_STATUS_ERROR then "Error"
    else "—"
    end
  end

  def account_sync_status_chip_class(account)
    case account.last_sync_status
    when EmailAccount::SYNC_STATUS_QUEUED, EmailAccount::SYNC_STATUS_RUNNING then "status-syncing"
    when EmailAccount::SYNC_STATUS_OK then "status-active"
    when EmailAccount::SYNC_STATUS_ERROR then "status-sync-error"
    else "status-paused"
    end
  end

  def backfill_status_chip_class(backfill)
    case backfill.status
    when GmailBackfill::STATUS_QUEUED, GmailBackfill::STATUS_RUNNING then "status-syncing"
    when GmailBackfill::STATUS_COMPLETED then "status-active"
    when GmailBackfill::STATUS_FAILED then "status-sync-error"
    else "status-paused"
    end
  end

  def confidence_meter(confidence)
    pct = (confidence.to_f * 100).round
    level = pct >= 85 ? "high" : (pct >= 60 ? "mid" : "low")
    tag.span(class: "confidence confidence-#{level}", title: "Model confidence #{pct}%") do
      tag.span(class: "confidence-track") { tag.span(class: "confidence-fill confidence-w-#{(pct / 10.0).round * 10}") } +
        tag.span("#{pct}%", class: "confidence-value")
    end
  end

  RESOLVED_STATUS_COPY = {
    TriageRecord::STATUS_APPROVED => "Approved",
    TriageRecord::STATUS_REJECTED => "Dismissed",
    TriageRecord::STATUS_USER_CORRECTED => "Corrected",
    TriageRecord::STATUS_AUTO_LABELED => "Auto-labeled",
    TriageRecord::STATUS_PENDING_APPROVAL => "Needs review"
  }.freeze

  def status_chip(status)
    tag.span(RESOLVED_STATUS_COPY.fetch(status, status.to_s.humanize), class: "status-chip status-#{status.to_s.dasherize}")
  end

  # Static (non-probing) description of where inference runs, for the sidebar footer.
  # Pass +model:+ (or an EmailAccount via +account:+) to surface the exact model id.
  def inference_status(model: nil, account: nil)
    resolved_model = model.presence ||
      account&.settings_data&.dig("model_preset").presence ||
      Carnelian::OpportunityAnalyzeChat::DEFAULT_MODEL

    if ENV["CARNELIAN_OFFLINE_MODE"] == "true" || ENV["BETA_OFFLINE_MODE"] == "true"
      { label: "Offline mode", detail: "Mock adapters", state: "offline", model: resolved_model }
    else
      url = Carnelian::Inference::Client.resolved_base_url
      { label: "JARVIS", detail: (URI.parse(url).host rescue url), state: "online", model: resolved_model }
    end
  end

  def analyze_model_for(opportunity)
    account_id = opportunity&.email_account_id
    account = account_id.present? ? EmailAccount.find_by(id: account_id) : nil
    account&.settings_data&.dig("model_preset").presence || Carnelian::OpportunityAnalyzeChat::DEFAULT_MODEL
  end
end
