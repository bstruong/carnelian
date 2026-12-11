# frozen_string_literal: true

module Carnelian
  # Deterministic shortlist for personalized recruiter/agency outreach.
  # Excludes automated job-alert digests and noreply blast lists.
  class RecruiterLeadCandidate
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

    # Reuse founder heuristics; allow/deny sender lists via OpportunitySenders YAML.
    THERAPY_CLINICAL_PATTERNS = FounderLeadCandidate::THERAPY_CLINICAL_PATTERNS
    RECRUITER_DOMAIN_PATTERNS = FounderLeadCandidate::RECRUITER_DOMAIN_PATTERNS
    RECRUITER_CONTENT_PATTERNS = FounderLeadCandidate::RECRUITER_CONTENT_PATTERNS
    JOB_BOARD_DIGEST_PATTERNS = FounderLeadCandidate::JOB_BOARD_DIGEST_PATTERNS
    TRANSACTIONAL_DOMAIN_PATTERNS = FounderLeadCandidate::TRANSACTIONAL_DOMAIN_PATTERNS
    CONSUMER_MAIL_DOMAINS = FounderLeadCandidate::CONSUMER_MAIL_DOMAINS
    LINKEDIN_NOISE_LOCALS = FounderLeadCandidate::LINKEDIN_NOISE_LOCALS

    attr_reader :email_message, :account, :triage

    def self.evaluate(email_message)
      new(email_message).evaluate
    end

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
          exclude_reason: "No personalized recruiter/agency signal"
        )
      end

      if score < MIN_SCORE
        return build_result(
          score: score,
          reasons: reasons,
          exclude_reason: "Below recruiter-lead score threshold (#{score} < #{MIN_SCORE})"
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
      known_recruiter_email? ||
        agency_domain? ||
        recruiter_language? ||
        recruiting_linkedin_dm? ||
        personalized_hiring_outreach?
    end

    def hard_exclude_reason
      destination = triage&.destination.to_s
      category = triage&.category.to_s

      return "Promotional or spam category" if %w[promotion spam].include?(category)
      return "ATS / application status" if category == "application"
      # Shipping/receipt triage can false-positive on email-tracking links; do not
      # hide clear recruiting outreach that was mislabeled.
      if %w[receipt shipping].include?(category) && !recruiting_overrides_collections?
        return "Receipt or shipping"
      end
      return "Known non-opportunity sender" if known_non_opportunity_email?
      return "Therapy / clinical intake" if therapy_clinical_signal?
      return "Job alert digest" if job_alert_signal?
      return "Job board digest" if job_board_digest_signal?
      return "Transactional / system domain" if transactional_domain?
      return "LinkedIn noise (non-DM)" if linkedin_noise?
      return "Bulk briefing digest" if destination == "briefing" && !recruiting_linkedin_dm?
      return "Automated no-reply sender" if noreply_like? && !recruiting_linkedin_dm? && !known_recruiter_email?
      return "Accepted founder seed (not recruiter demand)" if founder_seed?

      # Muted mail can still be recruiter outreach the user silenced — allow if
      # personalized recruiter signals remain; drop mute only when it was a digest.
      if destination == "mute" && (job_alert_signal? || job_board_digest_signal? || linkedin_noise?)
        return "Muted job digest / LinkedIn noise"
      end

      nil
    end

    def score_signals
      score = 0
      reasons = []

      if known_recruiter_email?
        score += 50
        reasons << "Known recruiter address"
      end

      if agency_domain?
        score += 40
        reasons << "Agency / talent domain"
      end

      if recruiter_language?
        score += 30
        reasons << "Recruiter / hiring language"
      end

      if recruiting_linkedin_dm?
        score += 35
        reasons << "LinkedIn DM with recruiting signal"
      end

      if personalized_hiring_outreach?
        score += 25
        reasons << "Personalized hiring outreach"
      end

      if person_shaped_address? && !noreply_like?
        score += 15
        reasons << "Person-shaped sender address"
      end

      if triage&.destination == "hold" && person_shaped_address?
        score += 10
        reasons << "Deferred human Hold"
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

    def known_recruiter_email?
      OpportunitySenders.allow_email?(address)
    end

    def recruiting_overrides_collections?
      known_recruiter_email? || agency_domain? || recruiter_language?
    end

    def known_non_opportunity_email?
      OpportunitySenders.deny_email?(address) ||
        OpportunitySenders.deny_domain?(domain) ||
        OpportunitySenders.deny_name?(email_message.sender)
    end

    def therapy_clinical_signal?
      THERAPY_CLINICAL_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def agency_domain?
      return false if address.blank?
      return false if linkedin_dm? && !recruiter_language?
      return false if address.end_with?("@linkedin.com")
      return true if OpportunitySenders.allow_domain?(domain)

      RECRUITER_DOMAIN_PATTERNS.any? { |pattern| address.match?(pattern) }
    end

    def recruiter_language?
      RECRUITER_CONTENT_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def personalized_hiring_outreach?
      return false unless person_shaped_address? && !noreply_like?
      return false if consumer_mail_domain? && !recruiting_linkedin_dm?

      recruiter_language? || content.match?(/\b(role|opportunity|hiring|interview|comp)\b/i)
    end

    def recruiting_linkedin_dm?
      linkedin_dm? && recruiter_language?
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

    def transactional_domain?
      TRANSACTIONAL_DOMAIN_PATTERNS.any? { |pattern| address.match?(pattern) || domain.match?(pattern) }
    end

    def noreply_like?
      local = address.split("@", 2).first.to_s
      DeterministicRanker::NOREPLY_SENDER_PATTERNS.any? { |pattern| address.match?(pattern) || local.match?(pattern) }
    end

    def consumer_mail_domain?
      CONSUMER_MAIL_DOMAINS.include?(domain)
    end

    def person_shaped_address?
      return false if address.blank?

      local = address.split("@", 2).first.to_s
      local.match?(/[a-z]+\.[a-z]+/i) || local.match?(/\A[a-z]{2,}\z/i)
    end

    def founder_seed?
      FounderLeadCandidate.seed_emails.include?(address) ||
        FounderLeadCandidate.seed_domains.include?(domain)
    end
  end
end
