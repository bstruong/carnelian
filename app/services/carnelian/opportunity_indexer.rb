# frozen_string_literal: true

module Carnelian
  # Deterministic index of inbound outreach candidates across mailboxes.
  # Reuses Recruiter/Founder lead shortlists + OpportunityFilter noreply skip.
  # Does not call Gmail; operates on already-synced EmailMessage rows.
  class OpportunityIndexer
    AccountReport = Struct.new(
      :email_account_id,
      :mailbox_email,
      :scanned,
      :surfaced,
      :skipped,
      :skip_reasons,
      :candidates,
      keyword_init: true
    )

    Candidate = Struct.new(
      :email_message_id,
      :kind,
      :signal,
      :score,
      :reasons,
      :sender,
      :subject,
      keyword_init: true
    )

    def self.run(accounts: EmailAccount.active.order(:id), year: nil)
      new(accounts, year: year).run
    end

    def initialize(accounts, year: nil)
      @accounts = Array(accounts)
      @year = normalize_year(year)
    end

    def run
      @accounts.map { |account| index_account(account) }
    end

    def summary(reports = run)
      {
        accounts: reports.size,
        scanned: reports.sum(&:scanned),
        surfaced: reports.sum(&:surfaced),
        skipped: reports.sum(&:skipped),
        year: @year,
        by_mailbox: reports.map do |report|
          {
            mailbox: report.mailbox_email,
            scanned: report.scanned,
            surfaced: report.surfaced,
            skipped: report.skipped,
            skip_reasons: report.skip_reasons
          }
        end
      }
    end

    private

    def normalize_year(year)
      return nil if year.blank? || year.to_s == "all"

      value = year.to_i
      value.positive? ? value : nil
    end

    def messages_scope(account)
      # unscope association order so find_each can batch by primary key
      scope = account.email_messages.unscope(:order).includes(:triage_record)
      return scope unless @year

      scope.where(received_at: Time.utc(@year, 1, 1)...Time.utc(@year + 1, 1, 1))
    end

    def index_account(account)
      skip_reasons = Hash.new(0)
      candidates = []
      scanned = 0

      messages_scope(account).find_each do |message|
        scanned += 1
        classify(message, candidates, skip_reasons)
      end

      AccountReport.new(
        email_account_id: account.id,
        mailbox_email: account.email,
        scanned: scanned,
        surfaced: candidates.size,
        skipped: scanned - candidates.size,
        skip_reasons: skip_reasons.sort_by { |_reason, count| -count }.to_h,
        candidates: candidates
      )
    end

    def classify(message, candidates, skip_reasons)
      address = SenderRule.extract_address(message.sender)

      if DeterministicRanker.noreply_like_address?(address)
        skip_reasons["noreply_automation"] += 1
        return
      end

      recruiter = RecruiterLeadCandidate.evaluate(message)
      if recruiter.candidate?
        candidates << Candidate.new(
          email_message_id: message.id,
          kind: "recruiter",
          signal: signal_for(recruiter.deterministic_score),
          score: recruiter.deterministic_score,
          reasons: recruiter.deterministic_reasons,
          sender: message.sender,
          subject: message.subject
        )
        return
      end

      founder = FounderLeadCandidate.evaluate(message)
      if founder.candidate?
        candidates << Candidate.new(
          email_message_id: message.id,
          kind: "founder",
          signal: signal_for(founder.deterministic_score),
          score: founder.deterministic_score,
          reasons: founder.deterministic_reasons,
          sender: message.sender,
          subject: message.subject
        )
        return
      end

      reason = recruiter.exclude_reason.presence ||
        founder.exclude_reason.presence ||
        "no_outreach_signal"
      skip_reasons[bucket_reason(reason)] += 1
    end

    def signal_for(score)
      return "high" if score.to_i >= 70
      return "medium" if score.to_i >= 40

      "low"
    end

    def bucket_reason(reason)
      case reason.to_s
      when /noreply|no-reply|automation|mailer/i then "noreply_automation"
      when /job alert|job board|digest/i then "job_digest"
      when /promotion|spam|briefing|transactional|linkedin noise/i then "bulk_or_noise"
      when /receipt|shipping|application|ats/i then "collections_not_outreach"
      when /non-opportunity|therapy|clinical/i then "personal_not_opportunity"
      when /below .*score|no personalized|no founder|founder seed|no outreach/i then "weak_or_no_signal"
      else reason.to_s.truncate(80)
      end
    end
  end
end
