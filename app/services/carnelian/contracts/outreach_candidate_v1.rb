# frozen_string_literal: true

require "digest"
require "json"
require "securerandom"

module Carnelian
  module Contracts
    # Builder + structural validator for outreach.candidate.v1.
    # Schema file at schemas/outreach.candidate.v1.json is the cross-app SoT;
    # Circles should mirror/vendor that file for ingest.
    class OutreachCandidateV1
      CONTRACT_VERSION = "outreach.candidate.v1"
      SCHEMA_PATH = Rails.root.join("schemas/outreach.candidate.v1.json")
      CONTACT_KINDS = %w[recruiter hm founder].freeze
      STAGES = %w[inbound_new].freeze
      SOURCES = %w[email].freeze
      PROVIDERS = %w[gmail].freeze

      Result = Struct.new(:ok?, :errors, :payload, keyword_init: true)

      def self.schema
        @schema ||= JSON.parse(File.read(SCHEMA_PATH))
      end

      def self.idempotency_key(mailbox_email:, provider_thread_id:, contact_email:, company_name:, role_title:)
        Digest::SHA256.hexdigest(
          [
            mailbox_email.to_s.downcase.strip,
            provider_thread_id.to_s,
            contact_email.to_s.downcase.strip,
            company_name.to_s.strip,
            role_title.to_s.strip
          ].join("|")
        )
      end

      # Builds a contract payload from an OpportunityCatalog row (or duck-type).
      def self.build_from_opportunity(
        opportunity,
        export_id: SecureRandom.uuid,
        confidence: nil,
        exported_at: Time.current.utc.iso8601
      )
        confidence ||= confidence_for(opportunity)
        thread_id = opportunity.respond_to?(:provider_thread_id) && opportunity.provider_thread_id.present? ?
          opportunity.provider_thread_id :
          "mock-thread-#{opportunity.id}"
        message_ids = if opportunity.respond_to?(:provider_message_ids) && opportunity.provider_message_ids.present?
          Array(opportunity.provider_message_ids)
        else
          [ "mock-msg-#{opportunity.id}" ]
        end

        payload = {
          "contract_version" => CONTRACT_VERSION,
          "export_id" => export_id.to_s,
          "idempotency_key" => idempotency_key(
            mailbox_email: opportunity.mailbox_email,
            provider_thread_id: thread_id,
            contact_email: opportunity.from_email,
            company_name: opportunity.company,
            role_title: opportunity.role
          ),
          "exported_at" => exported_at.to_s,
          "producer" => {
            "app" => "carnelian",
            "candidate_id" => opportunity.id.to_s,
            "confidence" => confidence.to_f
          },
          "mailbox" => {
            "email_address" => opportunity.mailbox_email.to_s,
            "provider" => "gmail"
          },
          "contact" => {
            "full_name" => opportunity.from_name.to_s,
            "email" => opportunity.from_email.to_s,
            "contact_kind" => opportunity.kind.to_s,
            "company_name" => opportunity.company.to_s
          },
          "opportunity" => {
            "company_name" => opportunity.company.to_s,
            "role_title" => opportunity.role.to_s,
            "stage" => "inbound_new",
            "source" => "email",
            "location" => nil,
            "salary_note" => nil,
            "jd_url" => nil,
            "notes" => opportunity.snippet.to_s.presence&.truncate(500)
          },
          "thread" => {
            "provider_thread_id" => thread_id.to_s,
            "subject" => opportunity.subject.to_s,
            "last_message_at" => exported_at.to_s
          },
          "evidence" => {
            "provider_message_ids" => message_ids.map(&:to_s),
            "snippet" => opportunity.snippet.to_s.truncate(500).presence
          }
        }

        validate(payload)
      end

      def self.validate(payload)
        errors = []
        hash = payload.is_a?(Hash) ? payload.deep_stringify_keys : {}

        require_keys(hash, %w[
          contract_version export_id idempotency_key exported_at
          producer mailbox contact opportunity thread evidence
        ], errors, path: "")

        errors << "contract_version must be #{CONTRACT_VERSION}" unless hash["contract_version"] == CONTRACT_VERSION
        errors << "export_id must be present" if blank_string?(hash["export_id"])
        errors << "idempotency_key must be 64-char hex" unless hash["idempotency_key"].to_s.match?(/\A[a-f0-9]{64}\z/)
        errors << "exported_at must be present" if blank_string?(hash["exported_at"])

        validate_producer(hash["producer"], errors)
        validate_mailbox(hash["mailbox"], errors)
        validate_contact(hash["contact"], errors)
        validate_opportunity(hash["opportunity"], errors)
        validate_thread(hash["thread"], errors)
        validate_evidence(hash["evidence"], errors)

        Result.new(ok?: errors.empty?, errors: errors, payload: hash)
      end

      def self.confidence_for(opportunity)
        case opportunity.signal.to_s
        when "high" then 0.92
        when "medium" then 0.7
        else 0.55
        end
      end
      private_class_method :confidence_for

      def self.require_keys(hash, keys, errors, path:)
        return errors << "#{path.presence || "payload"} must be an object" unless hash.is_a?(Hash)

        keys.each do |key|
          label = path.empty? ? key : "#{path}.#{key}"
          errors << "#{label} is required" unless hash.key?(key)
        end
      end
      private_class_method :require_keys

      def self.blank_string?(value)
        value.nil? || (value.is_a?(String) && value.strip.empty?)
      end
      private_class_method :blank_string?

      def self.validate_producer(producer, errors)
        require_keys(producer, %w[app candidate_id confidence], errors, path: "producer")
        return unless producer.is_a?(Hash)

        errors << "producer.app must be carnelian" unless producer["app"] == "carnelian"
        errors << "producer.candidate_id must be present" if blank_string?(producer["candidate_id"])
        conf = producer["confidence"]
        unless conf.is_a?(Numeric) && conf >= 0 && conf <= 1
          errors << "producer.confidence must be a number between 0 and 1"
        end
      end
      private_class_method :validate_producer

      def self.validate_mailbox(mailbox, errors)
        require_keys(mailbox, %w[email_address provider], errors, path: "mailbox")
        return unless mailbox.is_a?(Hash)

        errors << "mailbox.email_address must be present" if blank_string?(mailbox["email_address"])
        errors << "mailbox.provider must be gmail" unless PROVIDERS.include?(mailbox["provider"].to_s)
      end
      private_class_method :validate_mailbox

      def self.validate_contact(contact, errors)
        require_keys(contact, %w[full_name email contact_kind company_name], errors, path: "contact")
        return unless contact.is_a?(Hash)

        %w[full_name email company_name].each do |key|
          errors << "contact.#{key} must be present" if blank_string?(contact[key])
        end
        unless CONTACT_KINDS.include?(contact["contact_kind"].to_s)
          errors << "contact.contact_kind must be one of #{CONTACT_KINDS.join(", ")}"
        end
      end
      private_class_method :validate_contact

      def self.validate_opportunity(opportunity, errors)
        require_keys(
          opportunity,
          %w[company_name role_title stage source location salary_note jd_url notes],
          errors,
          path: "opportunity"
        )
        return unless opportunity.is_a?(Hash)

        errors << "opportunity.company_name must be present" if blank_string?(opportunity["company_name"])
        errors << "opportunity.role_title must be present" if blank_string?(opportunity["role_title"])
        errors << "opportunity.stage must be inbound_new" unless STAGES.include?(opportunity["stage"].to_s)
        errors << "opportunity.source must be email" unless SOURCES.include?(opportunity["source"].to_s)
        %w[location salary_note jd_url notes].each do |key|
          value = opportunity[key]
          next if value.nil?
          errors << "opportunity.#{key} must be a non-blank string when present" if blank_string?(value)
        end
      end
      private_class_method :validate_opportunity

      def self.validate_thread(thread, errors)
        require_keys(thread, %w[provider_thread_id subject last_message_at], errors, path: "thread")
        return unless thread.is_a?(Hash)

        %w[provider_thread_id subject last_message_at].each do |key|
          errors << "thread.#{key} must be present" if blank_string?(thread[key])
        end
      end
      private_class_method :validate_thread

      def self.validate_evidence(evidence, errors)
        require_keys(evidence, %w[provider_message_ids snippet], errors, path: "evidence")
        return unless evidence.is_a?(Hash)

        ids = evidence["provider_message_ids"]
        unless ids.is_a?(Array) && ids.any? && ids.all? { |id| !blank_string?(id) }
          errors << "evidence.provider_message_ids must contain at least one id"
        end
        snippet = evidence["snippet"]
        if snippet && (blank_string?(snippet) || snippet.to_s.length > 500)
          errors << "evidence.snippet must be null or a non-blank string ≤500 chars"
        end
      end
      private_class_method :validate_evidence
    end
  end
end
