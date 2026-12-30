# frozen_string_literal: true

module Yamlfmt
  # Temporary standard-Psych bridge used until psych-pure fixes:
  # - Psych::Pure::Source mixing character and byte line offsets after multibyte UTF-8 text; and
  # - Psych::Pure.parse_stream raising NoMethodError when comments: true is enabled.
  #
  # Once psych-pure provides accurate byte-based node locations and stream parsing,
  # Document can derive scalar ranges and block spans directly from Psych::Pure AST nodes
  # and this class can be removed.
  class PsychFallback
    BlockSpan = Data.define(:indicator_offset, :span_end_line)

    BLOCK_SCALAR_STYLES = [Psych::Nodes::Scalar::LITERAL, Psych::Nodes::Scalar::FOLDED].freeze

    def initialize(source, path:, lines:)
      @source = source
      @path = path
      @lines = lines
      @stream = parse_standard
      validate_single_document!
    end

    def node_ranges(pure_nodes)
      pure_scalars = pure_nodes.select { |node| node.is_a?(Psych::Nodes::Scalar) }
      return {} if pure_scalars.empty?

      psych_scalars = standard_nodes.select { |node| node.is_a?(Psych::Nodes::Scalar) }
      return {} unless pure_scalars.length == psych_scalars.length

      pure_scalars.zip(psych_scalars).each_with_object({}) do |(pure_node, psych_node), ranges|
        next unless pure_node.value == psych_node.value && pure_node.style == psych_node.style

        range = range_from_location(psych_node)
        next unless range
        next unless @source.byteslice(range.start_offset, range.length) == pure_node.source

        ranges[pure_node.object_id] = range
      end
    end

    def block_spans
      standard_nodes.filter_map do |node|
        next unless node.is_a?(Psych::Nodes::Scalar) && BLOCK_SCALAR_STYLES.include?(node.style)

        build_block_span(node)
      end
    end

    private

    def parse_standard
      Psych.parse_stream(@source, filename: @path)
    rescue Psych::SyntaxError => error
      raise ParseError, error.message
    end

    def validate_single_document!
      return unless @stream.children.length > 1

      raise UnsupportedFileError, "multiple YAML documents are not supported"
    end

    def standard_nodes
      @standard_nodes ||= walk(@stream).freeze
    end

    def walk(node, result = [])
      result << node
      node.children&.each { |child| walk(child, result) }
      result
    end

    def build_block_span(node)
      start_offset = byte_offset(node.start_line, node.start_column)
      indicator_offset = find_block_indicator_offset(start_offset)
      span_end = node.end_column.zero? ? node.end_line : node.end_line + 1
      span_end_line = [span_end, @lines.length].min

      BlockSpan.new(indicator_offset:, span_end_line:)
    end

    def find_block_indicator_offset(start_offset)
      offset = start_offset
      return offset unless @source.getbyte(offset) == 33

      offset += 1 while (byte = @source.getbyte(offset)) && ![9, 10, 13, 32].include?(byte)
      while (byte = @source.getbyte(offset))
        if [9, 10, 13, 32].include?(byte)
          offset += 1
        elsif byte == 35
          offset += 1 while (comment_byte = @source.getbyte(offset)) && comment_byte != 10 && comment_byte != 13
        else
          break
        end
      end
      offset
    end

    def range_from_location(node)
      start_offset = byte_offset(node.start_line, node.start_column)
      end_offset = byte_offset(node.end_line, node.end_column)
      SourceRange.new(start_offset:, end_offset:)
    rescue ArgumentError, IndexError
      nil
    end

    def byte_offset(line_index, character_column)
      line = @lines.fetch(line_index)
      prefix = line.text[0, character_column]
      raise ArgumentError, "column is outside the line" unless prefix

      line.start_offset + prefix.bytesize
    end
  end
end
