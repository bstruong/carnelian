# frozen_string_literal: true

require "cgi"

module Carnelian
  # Pulls concrete languages/frameworks/infra from an email when stated.
  # Deterministic catalog scan first; optional Watchtower fill-in.
  class TechStackExtractor
    Result = Struct.new(:tech_stack, :source, :model, keyword_init: true)

    CATALOG = [
      "Ruby", "Rails", "Python", "TypeScript", "JavaScript", "Node", "React", "Next.js",
      "Vue", "Angular", "Golang", "Rust", "Java", "Kotlin", "Swift", "iOS", "Android",
      "C++", "C#", ".NET", "PHP", "Elixir", "Phoenix", "Scala", "Clojure",
      "PostgreSQL", "MySQL", "MongoDB", "Redis", "Elasticsearch", "GraphQL", "gRPC",
      "AWS", "GCP", "Azure", "Kubernetes", "Docker", "Terraform", "Kafka", "Spark",
      "PyTorch", "TensorFlow", "LLM", "LangChain", "OpenAI", "RAG",
      "React Native", "Flutter", "Django", "Flask", "FastAPI", "Spring", "Express",
      "Tailwind", "Prisma", "Sidekiq", "Temporal", "Pulumi"
    ].freeze

    # Prefer multi-letter unambiguous tokens. "Go" alone is too noisy in English prose.
    ALIASES = {
      "ts" => "TypeScript",
      "js" => "JavaScript",
      "nodejs" => "Node",
      "node.js" => "Node",
      "nextjs" => "Next.js",
      "postgres" => "PostgreSQL",
      "postgresql" => "PostgreSQL",
      "k8s" => "Kubernetes",
      "golang" => "Golang",
      "go lang" => "Golang",
      "react.js" => "React",
      "reactjs" => "React",
      "llms" => "LLM",
      "large language models" => "LLM",
      "gpt" => "OpenAI",
      "chatgpt" => "OpenAI"
    }.freeze

    VAGUE = %w[
      unknown fullstack full-stack full\ stack software\ engineers backend frontend
      platform go ai ai-powered ml engineering eng swe
    ].freeze

    attr_reader :email_message, :model, :client

    def initialize(email_message, model: nil, client: nil, use_llm: true)
      @email_message = email_message
      @account = email_message.email_account
      @model = model.presence || @account.settings_data["model_preset"].presence || Carnelian::DEFAULT_MODEL_PRESET
      @client = client || FounderLeadExtractor.default_client
      @use_llm = use_llm
    end

    def extract!
      deterministic = self.class.scan_text(corpus)
      llm_stack = @use_llm ? llm_extract : []
      merged = (deterministic + llm_stack).filter_map { |t| self.class.canonicalize(t) }.uniq
      source =
        if deterministic.any? && llm_stack.any?
          "deterministic+watchtower"
        elsif deterministic.any?
          "deterministic"
        elsif llm_stack.any?
          "watchtower"
        else
          "none"
        end

      Result.new(tech_stack: merged.join(", "), source: source, model: @use_llm ? model : nil)
    rescue StandardError => e
      fallback = self.class.scan_text(corpus).filter_map { |t| self.class.canonicalize(t) }.join(", ")
      Result.new(tech_stack: fallback, source: "error:#{e.class}", model: model)
    end

    def self.merge_signals(*values)
      values.flat_map { |v| v.to_s.split(%r{[,;|/]}) }
            .filter_map { |t| canonicalize(t) }
            .uniq
            .join(", ")
    end

    def self.canonicalize(token)
      raw = token.to_s.strip
      return nil if raw.blank? || VAGUE.include?(raw.downcase)

      key = raw.downcase.gsub(/\s+/, " ")
      return ALIASES[key] if ALIASES.key?(key)

      CATALOG.find { |name| name.casecmp(raw).zero? } ||
        (raw.match?(/\A[A-Za-z][A-Za-z0-9.+#\-]{1,24}\z/) ? raw : nil)
    end

    def self.scan_text(text)
      hay = CGI.unescapeHTML(text.to_s)
      found = []
      CATALOG.each do |name|
        found << name if hay.match?(/\b#{Regexp.escape(name)}\b/i)
      end
      found << "Golang" if hay.match?(/\b(golang|go\s*lang)\b/i)
      ALIASES.each do |alias_name, canonical|
        next if found.include?(canonical)

        found << canonical if hay.match?(/\b#{Regexp.escape(alias_name)}\b/i)
      end
      found.uniq
    end

    private

    def corpus
      html = utf8_text(email_message.body_html)
      html_text = html.present? ? html.gsub(/<[^>]+>/, " ") : ""
      CGI.unescapeHTML(
        [
          utf8_text(email_message.subject),
          utf8_text(email_message.snippet),
          utf8_text(email_message.body_plain),
          html_text
        ].join("\n")
      ).truncate(6_000)
    end

    def utf8_text(value)
      str = value.to_s.dup
      str.force_encoding(Encoding::UTF_8)
      str = str.encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless str.valid_encoding?
      str
    end

    def llm_extract
      raw = client.chat_completion(
        model: model,
        messages: [
          {
            role: "system",
            content: <<~PROMPT
              Extract software technologies explicitly mentioned for the role or product.
              Only include concrete languages, frameworks, databases, cloud, or ML stacks
              stated in the email (e.g. Rails, TypeScript, Python, React, AWS, PostgreSQL,
              OpenAI, LLM). Do not invent. Do not return vague words like AI, fullstack,
              backend, or engineering. Return STRICT JSON.
            PROMPT
          },
          {
            role: "user",
            content: <<~PROMPT
              Extract tech stack from this recruiting/founder email if provided.

              EMAIL:
              From: #{email_message.sender}
              Subject: #{email_message.subject}
              Snippet: #{email_message.snippet}
              Body:
              #{corpus}

              RETURN STRICT JSON ONLY:
              {
                "tech_stack": ["TypeScript", "React"],
                "mentioned": true
              }
              If no stack is stated, return {"tech_stack":[],"mentioned":false}.
            PROMPT
          }
        ],
        json_mode: true,
        temperature: 0.0,
        max_tokens: 200
      )

      hash = raw.is_a?(Hash) ? raw : {}
      Array(hash["tech_stack"]).map(&:to_s)
    end
  end
end
