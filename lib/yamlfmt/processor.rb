# frozen_string_literal: true

module Yamlfmt
  class Processor
    Result = Data.define(:document, :source, :formatted_source, :findings, :warnings) do
      def changed?
        source != formatted_source
      end
    end

    def initialize(corrector: Corrector.new, validator: SafetyValidator.new)
      @corrector = corrector
      @validator = validator
    end

    def call(source, path: "<unknown>", rules: default_rules)
      document = Document.new(source, path:)
      findings = rules.flat_map { |rule| rule.call(document) }.freeze
      formatted_source = @corrector.call(source, findings)
      @validator.call(document, formatted_source) if formatted_source != source

      Result.new(document:, source:, formatted_source:, findings:, warnings: [].freeze)
    end

    private

    def default_rules
      Rule::Registry.rules.map(&:new)
    end
  end
end
