# frozen_string_literal: true

module Carnelian
  # Deterministic rank → route, then optional async LLM enrichment.
  class TriageService
    CLASSIFICATION_VERSION = "v10"

    attr_reader :email_message, :account

    def self.stale_for(account)
      return account.email_messages.none unless retriage_ready?(account)

      account.email_messages.joins(:triage_record)
        .where.not(triage_records: { classification_version: CLASSIFICATION_VERSION })
    end

    def self.retriage_ready?(account)
      account.classification_retriage_ready?
    end

    def self.needs_triage?(email_message)
      record = email_message.triage_record
      return true if record.nil?
      return false if record.classification_version == CLASSIFICATION_VERSION

      retriage_ready?(email_message.email_account)
    end

    def initialize(email_message)
      @email_message = email_message
      @account = email_message.email_account
    end

    def triage!(model: nil)
      existing = email_message.triage_record
      if existing && existing.classification_version != CLASSIFICATION_VERSION && !self.class.retriage_ready?(account)
        return existing
      end

      decision = Carnelian::DeterministicRanker.new(email_message).rank
      router = Carnelian::RoutingService.new(account)
      destination = router.normalize_destination(decision.destination)

      record = email_message.triage_record || email_message.build_triage_record(email_account: account)
      settings = account.settings_data

      needs_approval = decision.needs_approval
      # Suspect stays pending unless auto-route is enabled.
      if destination == "suspect" && !truthy?(settings["auto_quarantine_phishing"])
        needs_approval = true
      end

      status = needs_approval ? TriageRecord::STATUS_PENDING_APPROVAL : TriageRecord::STATUS_AUTO_LABELED
      applied_labels = []
      left_inbox = false

      if status == TriageRecord::STATUS_AUTO_LABELED
        labels = router.labels_for_destination(destination, suggested: decision.suggested_labels)
        prior = record.persisted? ? record.applied_labels_data : nil
        route_result = router.apply!(email_message, labels: labels, previously_applied: prior)
        applied_labels = route_result[:add_labels]
      end

      record.assign_attributes(
        category: decision.category,
        urgency: decision.urgency,
        confidence: decision.confidence,
        action_required: decision.action_required,
        summary: decision.reasons.first.to_s,
        suggested_labels_data: decision.suggested_labels,
        applied_labels_data: applied_labels,
        risk_indicators_data: destination == "suspect" ? decision.reasons : [],
        action_items_data: [],
        status: status,
        destination: destination,
        left_inbox: left_inbox,
        rank_score: decision.score,
        reasons_data: decision.reasons,
        model_id: "deterministic",
        queue_state: queue_state_for(decision, needs_approval),
        resolved_at: passive_result?(decision, needs_approval) ? Time.current : nil,
        classification_version: CLASSIFICATION_VERSION
      )
      begin
        record.save!
      rescue ActiveRecord::RecordNotUnique
        record = email_message.reload.triage_record
        record.assign_attributes(
          category: decision.category,
          urgency: decision.urgency,
          confidence: decision.confidence,
          action_required: decision.action_required,
          summary: decision.reasons.first.to_s,
          suggested_labels_data: decision.suggested_labels,
          applied_labels_data: applied_labels,
          risk_indicators_data: destination == "suspect" ? decision.reasons : [],
          action_items_data: [],
          status: status,
          destination: destination,
          left_inbox: left_inbox,
          rank_score: decision.score,
          reasons_data: decision.reasons,
          model_id: "deterministic",
          queue_state: queue_state_for(decision, needs_approval),
          resolved_at: passive_result?(decision, needs_approval) ? Time.current : nil,
          classification_version: CLASSIFICATION_VERSION
        )
        record.save!
      end

      SenderStat.record_sighting!(account, email_message.sender, focus: destination == "focus")

      notify_if_configured!(record) if needs_approval || record.urgency == "P1"
      enqueue_enrichment!(record) if truthy?(settings.fetch("llm_enrichment_enabled", true))

      record
    end

    private

    def queue_state_for(decision, needs_approval)
      passive_result?(decision, needs_approval) ? TriageRecord::QUEUE_DONE : TriageRecord::QUEUE_OPEN
    end

    def passive_result?(decision, needs_approval)
      return false if needs_approval || decision.action_required
      return true unless decision.destination == "hold" && decision.category.blank?

      # Quiet receipts/shipping complete; unknown or trained Hold stays in Process.
      decision.reasons.any? { |reason| reason.to_s.match?(/receipt|shipping|purchase|payment/i) }
    end

    def enqueue_enrichment!(record)
      return if ENV["CARNELIAN_OFFLINE_MODE"] == "true" || ENV["BETA_OFFLINE_MODE"] == "true"

      EnrichTriageJob.perform_later(record.id)
    end

    def notify_if_configured!(record)
      settings = account.settings_data
      if record.urgency == "P1"
        return unless truthy?(settings["notify_on_p1"])
      else
        return unless truthy?(settings["notify_on_uncertain"])
      end

      Carnelian::Notifications::NtfyService.notify_triage!(record)
    end

    def truthy?(value)
      value == true || value.to_s == "true" || value.to_s == "1"
    end
  end
end
