# frozen_string_literal: true

module Yamlfmt
  module Rule
    class FinalNewline < LineBased
      rule_id "final-newline"
      priority 300
      check_block_scalars

      def check_line(context)
        return unless context.last?

        document = context.document
        last_content_line = context.lines.reverse_each.find { |line| content_line?(line, document) }
        return remove_whitespace_only_source(document) unless last_content_line

        if last_content_line.ending.empty?
          return if document.unterminated_block_scalar?

          add_final_newline(document)
        else
          remove_extra_lines(document, last_content_line)
        end
      end

      private

      def content_line?(line, document)
        line.content.match?(/[^ \t]/) || document.inside_block_scalar?(line.number)
      end

      def remove_whitespace_only_source(document)
        range = SourceRange.new(start_offset: 0, end_offset: document.source.bytesize)
        correction(range, "whitespace-only file detected", "")
      end

      def add_final_newline(document)
        offset = document.source.bytesize
        range = SourceRange.new(start_offset: offset, end_offset: offset)
        correction(range, "final newline missing", document.preferred_line_ending)
      end

      def remove_extra_lines(document, last_content_line)
        start_offset = last_content_line.start_offset + last_content_line.text.bytesize
        return if start_offset == document.source.bytesize

        range = SourceRange.new(start_offset:, end_offset: document.source.bytesize)
        correction(range, "extra final newlines detected", "")
      end
    end

    Registry.register(FinalNewline)
  end
end
