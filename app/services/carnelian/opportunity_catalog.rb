# frozen_string_literal: true

require "cgi"

module Carnelian
  # Structured Job Opportunities feed for the default employment surface.
  # Built from OpportunityIndexer over real synced EmailMessage rows — never
  # invents mock catalog entries.
  class OpportunityCatalog
    Opportunity = Struct.new(
      :id, :company, :role, :from_name, :from_email, :kind, :signal,
      :subject, :snippet, :mailbox_email, :received_label, :reasons,
      :needs_confirm, :contract_version, :provider_thread_id, :provider_message_ids,
      :email_message_id, :email_message_ids, :email_account_id, :message_count,
      :received_at,
      keyword_init: true
    )

    CONTRACT_VERSION = "outreach.candidate.v1"
    DEFAULT_YEAR = 2026

    def self.default(year: DEFAULT_YEAR)
      from_accounts(EmailAccount.active.order(:id), year: year)
    end

    def self.from_accounts(accounts, year: DEFAULT_YEAR)
      accounts = Array(accounts)
      reports = OpportunityIndexer.new(accounts, year: year).run
      message_ids = reports.flat_map { |report| report.candidates.map(&:email_message_id) }
      messages = EmailMessage.includes(:email_account).where(id: message_ids).index_by(&:id)

      rows = reports.flat_map do |report|
        report.candidates.filter_map do |candidate|
          message = messages[candidate.email_message_id]
          next unless message

          row_from(message, candidate)
        end
      end

      new(group_by_thread(rows), auto_skipped: reports.sum(&:skipped), year: year)
    end

    # One opportunity card per Gmail conversation (account + thread_id).
    # Newest candidate message supplies the headline; full thread size is counted.
    def self.group_by_thread(rows)
      Array(rows)
        .group_by { |row| [ row[:mailbox_email], row[:provider_thread_id] ] }
        .map { |_key, group| merge_thread_rows(group) }
    end

    def self.merge_thread_rows(group)
      ordered = Array(group).sort_by { |row| [ row[:received_at] || Time.at(0), row[:email_message_id].to_i ] }
      newest = ordered.last
      thread_messages = thread_messages_for(
        email_account_id: newest[:email_account_id],
        provider_thread_id: newest[:provider_thread_id],
        fallback_ids: ordered.map { |row| row[:email_message_id] }
      )

      newest.merge(
        id: newest[:id],
        email_message_id: newest[:email_message_id],
        email_message_ids: thread_messages.map(&:id),
        message_count: thread_messages.size,
        provider_message_ids: thread_messages.map(&:remote_id).compact,
        reasons: ordered.flat_map { |row| Array(row[:reasons]) }.map(&:to_s).uniq
      )
    end

    def self.thread_messages_for(email_account_id:, provider_thread_id:, fallback_ids:)
      account_id = email_account_id.to_i
      thread_key = provider_thread_id.to_s
      if account_id.positive? && thread_key.present?
        scoped = EmailMessage.where(email_account_id: account_id, thread_id: thread_key)
          .order(:received_at, :id)
        return scoped.to_a if scoped.exists?
      end

      EmailMessage.where(id: Array(fallback_ids)).order(:received_at, :id).to_a
    end

    def self.row_from(message, candidate)
      from_email = SenderRule.extract_address(message.sender).to_s
      from_name = display_name_from(message.sender, from_email)
      company = company_from(from_email, message.subject)
      role = role_from(message.subject)

      {
        id: message.id.to_s,
        email_message_id: message.id,
        email_message_ids: [ message.id ],
        email_account_id: message.email_account_id,
        message_count: 1,
        company: company,
        role: role,
        from_name: from_name,
        from_email: from_email,
        kind: candidate.kind.to_s,
        signal: candidate.signal.to_s,
        subject: message.subject.to_s,
        snippet: plain_preview(message.snippet.presence || message.body_plain.to_s.truncate(280)),
        mailbox_email: message.email_account.email,
        received_at: message.received_at,
        received_label: received_label_for(message.received_at),
        reasons: Array(candidate.reasons),
        needs_confirm: candidate.signal.to_s != "high",
        provider_thread_id: message.thread_id.presence || message.remote_id,
        provider_message_ids: [ message.remote_id ].compact
      }
    end

    def self.display_name_from(sender, from_email)
      raw = sender.to_s.strip
      if raw.include?("<")
        name = raw.split("<", 2).first.to_s.strip.delete_prefix('"').delete_suffix('"').strip
        return name if name.present?
      end

      local = from_email.to_s.split("@", 2).first.to_s
      local.tr("._", " ").split.map(&:capitalize).join(" ").presence || from_email.to_s
    end

    def self.company_from(from_email, subject)
      domain = from_email.to_s.split("@", 2).last.to_s.downcase
      return "Unknown" if domain.blank?

      # Prefer registrant-looking label over consumer mail hosts.
      if FounderLeadCandidate::CONSUMER_MAIL_DOMAINS.include?(domain)
        subject_company = subject.to_s[/\bat\s+([A-Z][\w.&-]{1,40})/, 1]
        return subject_company if subject_company.present?
      end

      label = domain.split(".").first.to_s
      label.tr("-_", " ").split.map(&:capitalize).join(" ").presence || domain
    end

    def self.role_from(subject)
      text = subject.to_s.strip
      return "Opportunity" if text.blank?

      patterns = [
        /\b((?:Staff|Senior|Sr\.?|Principal|Lead|Junior|Jr\.?)?\s*(?:Forward Deployed|Product|Platform|Solutions|Full[- ]?Stack|Backend|Frontend|Software|SWE|FDE|SE)\s*(?:Engineer|Engineering)?)\b/i,
        /\b(Product Engineer|Forward Deployed Engineer|Solutions Engineer|Software Engineer|Staff Engineer)\b/i
      ]
      patterns.each do |pattern|
        match = text[pattern, 1]
        return match.strip if match.present?
      end

      text.truncate(80)
    end

    def self.received_label_for(received_at)
      return "Unknown" if received_at.blank?

      seconds = Time.current - received_at
      return "just now" if seconds < 60
      return "#{(seconds / 60).round}m ago" if seconds < 3600
      return "#{(seconds / 3600).round}h ago" if seconds < 86_400
      return "Yesterday" if seconds < 172_800
      return "#{(seconds / 86_400).round}d ago" if seconds < 2_592_000

      received_at.strftime("%b %-d, %Y")
    end

    # Gmail snippets are HTML-entity encoded; decode to plain text for UI/export.
    # Result is not html_safe — views must still escape (ERB <%= %>).
    def self.plain_preview(text)
      CGI.unescapeHTML(text.to_s)
    end

    def initialize(rows, auto_skipped: 0, year: DEFAULT_YEAR)
      @rows = Array(rows).map { |row| build(row) }
      @auto_skipped = auto_skipped.to_i
      @year = year.presence
    end

    attr_reader :year

    def all
      OpportunityFilter.visible(@rows).sort_by { |row| [ row.received_at || Time.at(0), row.id.to_s ] }.reverse
    end

    def hidden
      OpportunityFilter.hidden(@rows)
    end

    def find(id)
      key = id.to_s
      all.find do |row|
        row.id == key ||
          row.email_message_id.to_s == key ||
          row.provider_thread_id.to_s == key ||
          Array(row.email_message_ids).map(&:to_s).include?(key)
      end
    end

    # Ordered oldest → newest for UI + Analyze. Prefers account+thread_id, else id list.
    def thread_messages(opportunity)
      self.class.thread_messages_for(
        email_account_id: opportunity.email_account_id,
        provider_thread_id: opportunity.provider_thread_id,
        fallback_ids: Array(opportunity.email_message_ids).presence || [ opportunity.email_message_id ]
      )
    end

    def stats
      visible = all
      {
        open: visible.size,
        needs_confirm: visible.count(&:needs_confirm),
        auto_skipped: @auto_skipped,
        year: @year
      }
    end

    def export_payload(opportunity)
      result = Contracts::OutreachCandidateV1.build_from_opportunity(opportunity)
      raise ArgumentError, "Invalid outreach.candidate.v1 payload: #{result.errors.join("; ")}" unless result.ok?

      result.payload
    end

    private

    def build(row)
      attrs = row.to_h.symbolize_keys
      Opportunity.new(
        **attrs,
        contract_version: attrs.fetch(:contract_version, CONTRACT_VERSION)
      )
    end
  end
end
