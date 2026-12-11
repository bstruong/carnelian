# frozen_string_literal: true

require "set"

module Carnelian
  # File-backed allow/deny lists for opportunity sender corrections.
  # Source of truth: config/opportunity_senders.yml (not DB yet).
  class OpportunitySenders
    CONFIG_PATH = Rails.root.join("config/opportunity_senders.yml")

    class << self
      def allow_email?(address)
        allow_emails.include?(normalize_email(address))
      end

      def deny_email?(address)
        deny_emails.include?(normalize_email(address))
      end

      def allow_domain?(domain_or_address)
        haystack = normalize_domain(domain_or_address)
        return false if haystack.blank?

        allow_domains.any? { |domain| haystack == domain || haystack.end_with?(".#{domain}") }
      end

      def deny_domain?(domain_or_address)
        haystack = normalize_domain(domain_or_address)
        return false if haystack.blank?

        deny_domains.any? { |domain| haystack == domain || haystack.end_with?(".#{domain}") }
      end

      # Match display names from "Name <addr@x.com>" against deny.names (synthetic clinical/family).
      def deny_name?(sender)
        display = display_name_from(sender)
        return false if display.blank?

        needle_tokens = name_tokens(display)
        return false if needle_tokens.empty?

        deny_names.any? do |denied|
          denied_tokens = name_tokens(denied)
          next false if denied_tokens.empty?

          # Exact token-set match (order-insensitive): "Relative, Sam" == "Sam Relative".
          # Avoid subset matches that would false-positive single tokens like "Thu".
          denied_tokens == needle_tokens
        end
      end

      def allow_emails
        config.fetch(:allow_emails)
      end

      def deny_emails
        config.fetch(:deny_emails)
      end

      def allow_domains
        config.fetch(:allow_domains)
      end

      def deny_domains
        config.fetch(:deny_domains)
      end

      def deny_names
        config.fetch(:deny_names)
      end

      def reset!
        remove_instance_variable(:@config) if defined?(@config)
      end

      private

      def config
        @config ||= load_config!
      end

      def load_config!
        raw = YAML.safe_load_file(CONFIG_PATH) || {}
        allow = raw.fetch("allow", {})
        deny = raw.fetch("deny", {})

        {
          allow_emails: freeze_set(allow["emails"]),
          allow_domains: freeze_set(allow["domains"]),
          deny_emails: freeze_set(deny["emails"]),
          deny_domains: freeze_set(deny["domains"]),
          deny_names: freeze_set(Array(deny["names"]).map { |value| normalize_name(value) })
        }.freeze
      end

      def freeze_set(values)
        Set.new(Array(values).map { |value| value.to_s.downcase.strip }.reject(&:blank?)).freeze
      end

      def normalize_email(value)
        value.to_s.downcase.strip
      end

      def normalize_domain(value)
        text = value.to_s.downcase.strip
        return "" if text.blank?

        text.include?("@") ? text.split("@", 2).last.to_s : text
      end

      def display_name_from(sender)
        raw = sender.to_s.strip
        return "" if raw.blank?

        if raw.include?("<")
          raw.split("<", 2).first.to_s.strip.delete_prefix('"').delete_suffix('"').strip
        else
          ""
        end
      end

      def normalize_name(value)
        value.to_s.downcase.gsub(/[,\s]+/, " ").strip
      end

      def name_tokens(value)
        normalize_name(value).split.reject(&:blank?).uniq.sort
      end
    end
  end
end
