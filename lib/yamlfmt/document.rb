# frozen_string_literal: true

require "date"
require "psych/pure"

module Yamlfmt
  class Document
    Line = Data.define(:text, :content, :ending, :number, :start_offset)
    BlockScalar = Data.define(:header_line, :body_range, :chomping, :unterminated)

    STANDARD_TAG_PREFIX = "tag:yaml.org,2002:"

    attr_reader :source, :path, :ast, :lines

    def initialize(source, path: "<unknown>")
      @source = source.dup.freeze
      @path = path.to_s
      validate_encoding!
      @lines = build_lines.freeze
      fallback = PsychFallback.new(@source, path: @path, lines: @lines)
      @ast = parse_pure
      validate_supported!
      @node_ranges = fallback.node_ranges(each_node).freeze
      @block_scalars = build_block_scalars(fallback.block_spans).freeze
      @block_scalar_lines = build_block_scalar_lines.freeze
    end

    def each_line(&block)
      return enum_for(__method__) unless block

      lines.each(&block)
    end

    def each_node(root = ast, &block)
      return enum_for(__method__, root) unless block
      return if root.nil? || root == false

      yield root
      root.children&.each { |child| each_node(child, &block) }
    end

    def range_for(node)
      @node_ranges[node.object_id]
    end

    def scalar_ranges(style: nil)
      @scalar_ranges ||= {}
      @scalar_ranges[style] ||= each_node.filter_map do |node|
        next unless node.is_a?(Psych::Nodes::Scalar)
        next unless style.nil? || node.style == style

        range_for(node)
      end.freeze
    end

    def block_scalar?
      !@block_scalars.empty?
    end

    def inside_block_scalar?(line_number)
      @block_scalar_lines.key?(line_number)
    end

    def unterminated_block_scalar?
      @block_scalars.any?(&:unterminated)
    end

    def empty_yaml?
      @ast.nil?
    end

    def comment_values
      return comment_only_values if empty_yaml?

      seen = {}
      values = each_node.flat_map do |node|
        next [] unless node.respond_to?(:comments?) && node.comments?

        (node.comments.leading + node.comments.trailing).filter_map do |comment|
          next if seen[comment.object_id]

          seen[comment.object_id] = true
          normalize_comment(comment.value)
        end
      end

      values.sort
    end

    def preferred_line_ending
      endings = lines.filter_map { |line| line.ending unless line.ending.empty? }
      return "\n" if endings.empty?

      endings.tally.max_by { |ending, count| [count, -endings.index(ending)] }.first
    end

    def line_and_column(byte_offset)
      raise ArgumentError, "offset is outside the source" unless byte_offset.between?(0, source.bytesize)

      line = lines.reverse_each.find { |candidate| candidate.start_offset <= byte_offset }
      return [1, 1] unless line

      prefix = source.byteslice(line.start_offset, byte_offset - line.start_offset)
      [line.number, prefix.length + 1]
    end

    private

    def validate_encoding!
      if source.start_with?("\uFEFF")
        raise UnsupportedFileError, "byte order marks are not supported"
      end

      return if source.encoding == Encoding::UTF_8 && source.valid_encoding?

      raise UnsupportedFileError, "only valid UTF-8 input is supported"
    end

    def parse_pure
      parsed = Psych::Pure.parse(source, filename: path, comments: true)
      parsed || nil
    rescue Psych::SyntaxError => error
      raise ParseError, error.message
    rescue Psych::Pure::InternalException, NoMethodError => error
      raise UnsupportedFileError, "psych-pure could not parse this document: #{error.message}"
    end

    def validate_supported!
      each_node do |node|
        if custom_tag?(node)
          raise UnsupportedFileError, "custom YAML tags are not supported"
        end

        if node.is_a?(Psych::Nodes::Scalar) && node.anchor
          raise UnsupportedFileError, "anchors on scalar values are not supported"
        end
      end
    end

    def custom_tag?(node)
      return false unless node.respond_to?(:tag)

      tag = node.tag
      tag && tag != "!" && !tag.start_with?(STANDARD_TAG_PREFIX)
    end

    def build_block_scalars(block_spans)
      block_spans.map { |span| build_block_scalar(span) }
    end

    def build_block_scalar(span)
      header_line, = line_and_column(span.indicator_offset)
      chomping, explicit_indent = parse_block_header_indicators(span.indicator_offset + 1)
      body_start = header_line + 1
      span_end = span.span_end_line

      if body_start > span_end
        return BlockScalar.new(
          header_line:,
          body_range: body_start...body_start,
          chomping:,
          unterminated: false
        )
      end

      last_body = trim_chomped_trailing_lines(body_start, span_end, chomping:, explicit_indent:)
      body_range = body_start..last_body
      unterminated = !body_range.size.zero? &&
        last_body == lines.length &&
        lines[last_body - 1].ending.empty? &&
        chomping != :strip

      BlockScalar.new(header_line:, body_range:, chomping:, unterminated:)
    end

    def parse_block_header_indicators(offset)
      indicators = +""
      cursor = offset
      while (byte = source.getbyte(cursor)) && block_header_indicator_byte?(byte)
        indicators << byte.chr
        cursor += 1
      end

      chomping = if indicators.include?("+")
        :keep
      elsif indicators.include?("-")
        :strip
      else
        :clip
      end

      [chomping, indicators.match?(/[1-9]/)]
    end

    def block_header_indicator_byte?(byte)
      byte.between?(49, 57) || byte == 43 || byte == 45
    end

    def trim_chomped_trailing_lines(body_start, span_end, chomping:, explicit_indent:)
      return span_end if chomping == :keep

      max_chomped_spaces = chomped_space_limit(body_start, span_end, explicit_indent:)
      last_body = span_end
      while last_body >= body_start
        content = lines[last_body - 1].content
        break unless chomped_blank_content?(content, max_chomped_spaces)

        last_body -= 1
      end
      last_body
    end

    def chomped_space_limit(body_start, span_end, explicit_indent:)
      return 0 if explicit_indent

      first_content = (body_start..span_end).lazy.map { |number| lines[number - 1].content }.find do |content|
        content.match?(/[^ ]/)
      end
      first_content ? first_content[/\A */].bytesize : 0
    end

    def chomped_blank_content?(content, max_chomped_spaces)
      content.empty? || (content.bytesize <= max_chomped_spaces && content.match?(/\A *\z/))
    end

    def build_block_scalar_lines
      @block_scalars.each_with_object({}) do |block_scalar, map|
        block_scalar.body_range.each { |line_number| map[line_number] = true }
      end
    end

    def build_lines
      result = []
      start_offset = 0
      index = 0

      while index < source.bytesize
        byte = source.getbyte(index)
        if byte == 13 || byte == 10
          ending_length = (byte == 13 && source.getbyte(index + 1) == 10) ? 2 : 1
          result << build_line(start_offset, index, ending_length, result.length + 1)
          index += ending_length
          start_offset = index
        else
          index += 1
        end
      end

      result << build_line(start_offset, source.bytesize, 0, result.length + 1) if start_offset < source.bytesize
      result
    end

    def build_line(start_offset, content_end, ending_length, number)
      content = source.byteslice(start_offset, content_end - start_offset)
      ending = source.byteslice(content_end, ending_length)
      Line.new(
        text: "#{content}#{ending}",
        content:,
        ending:,
        number:,
        start_offset:
      )
    end

    def comment_only_values
      lines.filter_map do |line|
        content = line.content.lstrip
        normalize_comment(content) if content.start_with?("#")
      end.sort
    end

    def normalize_comment(value)
      value.sub(/[ \t]+\z/, "")
    end
  end
end
