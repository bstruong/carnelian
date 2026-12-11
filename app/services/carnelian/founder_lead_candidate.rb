# frozen_string_literal: true

require "json"

module Carnelian
  # Deterministic shortlist for founder/operator outreach export.
  # Does not change inbox destinations; used only by email:export_founder_leads.
  class FounderLeadCandidate
    Result = Struct.new(
      :email_message_id,
      :email_account_id,
      :sender,
      :subject,
      :received_at,
      :deterministic_score,
      :deterministic_reasons,
      :exclude_reason,
      :candidate?,
      keyword_init: true
    )

    MIN_SCORE = 40

    CONSUMER_MAIL_DOMAINS = %w[
      gmail.com googlemail.com outlook.com hotmail.com live.com yahoo.com
      icloud.com me.com mac.com proton.me protonmail.com aol.com linkedin.com
      msn.com ymail.com
    ].freeze

    # Bootstrap seeds (synthetic); merged with founder_leads.jsonl at runtime.
    BOOTSTRAP_SEED_EMAILS = %w[
      bianca@startup.example
      yuxin@product.example
      yzhu@studio.example
      de@metrics.example
      sliu@health.example
    ].freeze

    BOOTSTRAP_SEED_DOMAINS = %w[
      startup.example
      product.example
      studio.example
      metrics.example
      health.example
    ].freeze

    # Allow/deny emails + agency domains live in config/opportunity_senders.yml
    # (Carnelian::OpportunitySenders). Prefer address over domain when the company
    # itself may still be a product org with mixed senders.

    THERAPY_CLINICAL_PATTERNS = [
      /\btherapist\b/i,
      /\btherapy\b/i,
      /\bclinical (intake|assessment)\b/i,
      /\binformed consent\b/i,
      /\bintake form\b/i,
      /\b(initial )?intake\b/i,
      /\brelease of information\b/i,
      /\bIvy Pay\b/i,
      /\bDIVA[\s-]?5\b/i
    ].freeze

    # Generic agency/talent heuristics. Explicit domains are in opportunity_senders.yml.
    RECRUITER_DOMAIN_PATTERNS = [
      /@talent\./i,
      /talent\./i,
      /techsearch/i,
      /recruit(ing|er|ment)/i,
      /hirebridge/i,
      /jobvite/i,
      /linkedin\.com\z/i
    ].freeze

    RECRUITER_CONTENT_PATTERNS = [
      /\brecruiter\b/i,
      /\brecruiting\b/i,
      /\btalent (partner|acquisition|sourcer)\b/i,
      /\bsourcer\b/i,
      /\bstaffing (agency|firm)\b/i,
      /\bexecutive search\b/i,
      /\bI('m| am) (a |an )?(technical )?recruiter\b/i,
      /\bopen role\b/i,
      /\bopen (eng|engineering) role\b/i,
      /\bengineering opportunity\b/i,
      /\bforward[-\s]?deployed engineer\b/i,
      /\bcomp range\b/i,
      /\bbase salary\b/i,
      /\bfounding (full[-\s]?stack|engineer|role)\b/i,
      /\b(full[-\s]?stack|backend|frontend|software) (engineer|role)s?\b/i,
      /\b(roles?|engineer|engineering) @/i,
      /\bengineering @/i,
      /\bHelp Build the Future\b/i,
      /\b\$\d{2,3}\s*[kK]\b/,
      /\b\$\d{1,3}M\s+Series [ABC]\b/i,
      /\bPearVC-backed\b/i,
      /\bbacked company\b/i
    ].freeze

    TRANSACTIONAL_DOMAIN_PATTERNS = [
      /rabbitsign\.com\z/i,
      /simplepractice\.com\z/i,
      /luma-mail\.com\z/i,
      /luma\.com\z/i,
      /ecrmemail\./i,
      /my\.brother\.com\z/i,
      /amazon\.com\z/i,
      /@order-update@/i,
      /shipment-tracking@/i,
      /auto-confirm@/i,
      /calendar\.luma-mail\.com\z/i,
      /user\.luma-mail\.com\z/i,
      /hs-send\.com\z/i,
      /transactional\.hs-send\.com\z/i
    ].freeze

    FOUNDER_CONTENT_PATTERNS = [
      /\bco-?founders?\b/i,
      /\btechnical founders?\b/i,
      /\bfounders?\b/i,
      /\bCEO\b/,
      /\bCTO\b/,
      /\bCOO\b/,
      /\bowner\b/i,
      /\bbuilding (a |an )?(new )?(startup|company|product)\b/i,
      /\bwe('re| are) building\b/i,
      /\bour startup\b/i,
      /\bearly[-\s]?stage\b/i,
      /\bin stealth\b/i,
      /\bY Combinator\b/i,
      /\bYC\b/,
      /\bseed(-|\s)?stage\b/i,
      /\bSeries [ABC]\b/
    ].freeze

    # Soft intros only count on person@company domains (not Gmail/etc).
    OPERATOR_SOFT_PATTERNS = [
      /\bcoffee\??\b/i,
      /\bquick chat\b/i,
      /\bwould love to connect\b/i,
      /\breconnect\b/i,
      /\bgrab (a |some )?time\b/i,
      /\bcatch up\b/i
    ].freeze

    LOCATION_PATTERNS = [
      /\bSan Francisco\b/i,
      /\bSF Bay\b/i,
      /\bBay Area\b/i,
      /\bPeninsula\b/i,
      /\bSouth Bay\b/i,
      /\bSOMA\b/i
    ].freeze

    LINKEDIN_NOISE_LOCALS = %w[
      jobalerts-noreply
      notifications-noreply
      updates-noreply
      editors-noreply
    ].freeze

    JOB_BOARD_DIGEST_PATTERNS = [
      /@ycombinator\.com\z/i,
      /workatastartup@/i,
      /\byc startup jobs\b/i,
      /\bjobs? for you:\b/i,
      /@builtin\.com\z/i,
      /@mail\.builtin\.com\z/i,
      /@hi\.wellfound\.com\z/i,
      /@mail\.wellfound\.com\z/i,
      /@mail\.getclera\.com\z/i,
      /@getclera\.com\z/i,
      /\bnew software engineering job matches\b/i,
      /\b\d+\s+new roles? for\b/i
    ].freeze

    class << self
      def seed_emails
        load_seeds! unless defined?(@seed_emails) && @seed_emails
        @seed_emails
      end

      def seed_domains
        load_seeds! unless defined?(@seed_domains) && @seed_domains
        @seed_domains
      end

      def reset_seeds!
        remove_instance_variable(:@seed_emails) if defined?(@seed_emails)
        remove_instance_variable(:@seed_domains) if defined?(@seed_domains)
      end

      def evaluate(email_message)
        new(email_message).evaluate
      end

      def load_seeds!
        emails = BOOTSTRAP_SEED_EMAILS.map(&:downcase)
        domains = BOOTSTRAP_SEED_DOMAINS.map(&:downcase)

        path = artifact_seed_path
        if path && File.exist?(path)
          File.foreach(path) do |line|
            next if line.blank?

            begin
              row = JSON.parse(line)
            rescue JSON::ParserError
              next
            end

            email = row["person_email"].to_s.downcase.strip
            next if email.blank?

            emails << email
            domain = email.split("@", 2).last.to_s
            domains << domain if domain.present? && CONSUMER_MAIL_DOMAINS.exclude?(domain)
          end
        end

        @seed_emails = emails.uniq
        @seed_domains = domains.uniq
      end

      def artifact_seed_path
        dir = ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts").to_s)
        File.join(dir, "founder_leads.jsonl")
      end
    end

    attr_reader :email_message, :account, :triage

    def initialize(email_message)
      @email_message = email_message
      @account = email_message.email_account
      @triage = email_message.triage_record
    end

    def evaluate
      if (reason = hard_exclude_reason)
        return build_result(score: 0, reasons: [], exclude_reason: reason)
      end

      score, reasons = score_signals
      unless include_gate?
        return build_result(
          score: score,
          reasons: reasons,
          exclude_reason: "No founder/operator language or LinkedIn DM signal"
        )
      end

      if score < MIN_SCORE
        return build_result(
          score: score,
          reasons: reasons,
          exclude_reason: "Below founder-lead score threshold (#{score} < #{MIN_SCORE})"
        )
      end

      build_result(score: score, reasons: reasons, exclude_reason: nil)
    end

    private

    def build_result(score:, reasons:, exclude_reason:)
      Result.new(
        email_message_id: email_message.id,
        email_account_id: account.id,
        sender: email_message.sender,
        subject: email_message.subject,
        received_at: email_message.received_at,
        deterministic_score: score,
        deterministic_reasons: reasons,
        exclude_reason: exclude_reason,
        candidate?: exclude_reason.nil?
      )
    end

    def include_gate?
      founder_language? ||
        operator_soft_on_company_domain? ||
        linkedin_dm? ||
        accepted_seed? ||
        personal_company_domain?
    end

    def hard_exclude_reason
      destination = triage&.destination.to_s
      category = triage&.category.to_s

      return "Muted or quarantined destination" if %w[mute suspect].include?(destination)
      return "Promotional or spam category" if %w[promotion spam].include?(category)
      return "ATS / application status" if category == "application"
      # Shipping/receipt triage can false-positive on email-tracking links; do not
      # hide clear founder/operator outreach that was mislabeled.
      if %w[receipt shipping].include?(category) && !founder_overrides_collections?
        return "Receipt or shipping"
      end
      return "Known non-opportunity sender" if known_non_opportunity_email?
      return "Therapy / clinical intake" if therapy_clinical_signal?
      return "Job alert digest" if job_alert_signal?
      return "Job board digest" if job_board_digest_signal?
      return "ATS platform sender" if ats_platform_sender?
      return "Transactional / system domain" if transactional_domain?
      return "LinkedIn noise (non-DM)" if linkedin_noise?
      return "Recruiter / agency signal" if recruiter_signal?
      return "Hiring / role posting" if hiring_post_signal?
      return "Bulk briefing (not a LinkedIn DM)" if destination == "briefing" && !linkedin_dm?
      return "No-reply / system sender" if noreply_like? && !linkedin_dm?

      nil
    end

    def score_signals
      score = 0
      reasons = []

      if linkedin_dm?
        score += 40
        reasons << "LinkedIn direct message"
      end

      if %w[actionable important].include?(triage&.category.to_s) ||
          Array(triage&.suggested_labels_data).include?("People")
        score += 35
        reasons << "People / actionable triage"
      end

      if founder_language?
        score += 30
        reasons << "Founder/operator language"
      end

      if operator_soft_on_company_domain?
        score += 25
        reasons << "Soft operator intro on company domain"
      end

      if accepted_seed?
        score += 35
        reasons << "Previously accepted founder seed"
      end

      if personal_company_domain?
        score += 30
        reasons << "Personal mail from company domain"
      end

      if focused_sender_rule?
        score += 25
        reasons << "Sender previously trained as Focus"
      end

      if person_shaped_address? && !noreply_like?
        score += 15
        reasons << "Person-shaped sender address"
      end

      if triage&.destination == "hold" && triage&.category == "reference" && person_shaped_address?
        score += 10
        reasons << "Deferred human Hold"
      end

      if location_signal?
        score += 10
        reasons << "SF / Bay Area cue"
      end

      [ score, reasons ]
    end

    def address
      @address ||= SenderRule.extract_address(email_message.sender)
    end

    def domain
      @domain ||= address.split("@", 2).last.to_s.downcase
    end

    def content
      @content ||= [
        email_message.sender, email_message.subject, email_message.snippet,
        email_message.body_plain.to_s.truncate(4_000)
      ].join(" ")
    end

    def company_mail_domain?
      domain.present? && CONSUMER_MAIL_DOMAINS.exclude?(domain)
    end

    def accepted_seed?
      return false if address.blank?

      self.class.seed_emails.include?(address) ||
        (domain.present? && self.class.seed_domains.include?(domain))
    end

    def operator_soft_on_company_domain?
      return false unless person_shaped_address? && company_mail_domain? && !noreply_like?

      OPERATOR_SOFT_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def personal_company_domain?
      return false unless person_shaped_address? && company_mail_domain? && !noreply_like?
      return false if transactional_domain? || recruiter_signal? || hiring_post_signal?
      return false if thin_or_empty_content?
      return false if known_non_opportunity_email? || therapy_clinical_signal?

      labels = email_message.remote_labels_data.map(&:to_s)
      personal = labels.include?("CATEGORY_PERSONAL")
      people = %w[actionable important].include?(triage&.category.to_s) ||
        Array(triage&.suggested_labels_data).include?("People")

      personal || people
    end

    def known_non_opportunity_email?
      OpportunitySenders.deny_email?(address) ||
        OpportunitySenders.deny_domain?(domain) ||
        OpportunitySenders.deny_name?(email_message.sender)
    end

    def founder_overrides_collections?
      OpportunitySenders.allow_email?(address) ||
        OpportunitySenders.allow_domain?(domain) ||
        founder_language?
    end

    def therapy_clinical_signal?
      THERAPY_CLINICAL_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def thin_or_empty_content?
      body = email_message.body_plain.to_s.strip
      snippet = email_message.snippet.to_s.strip
      body.blank? && snippet.blank?
    end

    def linkedin_dm?
      email_message.sender.to_s.match?(/\(via LinkedIn\)/i)
    end

    def linkedin_noise?
      return false unless address.end_with?("@linkedin.com") || address.end_with?(".linkedin.com")
      return false if linkedin_dm?

      local = address.split("@", 2).first.to_s.downcase
      LINKEDIN_NOISE_LOCALS.include?(local) || local.include?("noreply") || local.include?("donotreply")
    end

    def job_alert_signal?
      return true if DeterministicRanker::JOB_ALERT_SENDER_PATTERNS.any? { |pattern| address.match?(pattern) }

      sender_and_subject = [ email_message.sender, email_message.subject ].join(" ")
      DeterministicRanker::JOB_ALERT_CONTENT_PATTERNS.any? { |pattern| sender_and_subject.match?(pattern) }
    end

    def job_board_digest_signal?
      sender_and_subject = [ email_message.sender, email_message.subject ].join(" ")
      JOB_BOARD_DIGEST_PATTERNS.any? { |pattern| address.match?(pattern) || sender_and_subject.match?(pattern) }
    end

    def ats_platform_sender?
      DeterministicRanker::ATS_PLATFORM_SENDER_PATTERNS.any? { |pattern| address.match?(pattern) }
    end

    def noreply_like?
      local = address.split("@", 2).first.to_s
      DeterministicRanker::NOREPLY_SENDER_PATTERNS.any? { |pattern| address.match?(pattern) || local.match?(pattern) }
    end

    def transactional_domain?
      TRANSACTIONAL_DOMAIN_PATTERNS.any? { |pattern| address.match?(pattern) || domain.match?(pattern) }
    end

    def hiring_post_signal?
      RECRUITER_CONTENT_PATTERNS.any? { |pattern| content.match?(pattern) } &&
        content.match?(/\bfounding (full[-\s]?stack|engineer|role)\b|\b\$\d{2,3}\s*[kK]\b|\bPearVC-backed\b/i)
    end

    def recruiter_signal?
      return true if OpportunitySenders.allow_email?(address)
      return true if OpportunitySenders.allow_domain?(domain) && !linkedin_dm?
      return true if RECRUITER_DOMAIN_PATTERNS.any? { |pattern| address.match?(pattern) } && !linkedin_dm?
      return true if RECRUITER_CONTENT_PATTERNS.any? { |pattern| content.match?(pattern) }

      false
    end

    def founder_language?
      FOUNDER_CONTENT_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def location_signal?
      LOCATION_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def person_shaped_address?
      return false if address.blank?

      local = address.split("@", 2).first.to_s
      local.match?(/[a-z]+\.[a-z]+/i) || local.match?(/\A[a-z]{2,}\z/i)
    end

    def focused_sender_rule?
      account.sender_rules.exists?(pattern: address, destination: %w[focus inbox])
    end
  end
end
