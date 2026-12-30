# frozen_string_literal: true

require "test_helper"

class PsychFallbackTest < Minitest::Test
  def test_recovers_byte_ranges_and_block_spans_after_multibyte_text
    source = <<~YAML
      日本語: "値"
      本文: !!str
        # tag comment
        |+
        こんにちは
      最後: 'ok'
    YAML
    document = Yamlfmt::Document.new(source, path: "example.yml")
    fallback = Yamlfmt::PsychFallback.new(source, path: "example.yml", lines: document.lines)

    ranges = fallback.node_ranges(document.each_node)
    quoted_slices = document.each_node.filter_map do |node|
      next unless node.is_a?(Psych::Nodes::Scalar) && ["\"値\"", "'ok'"].include?(node.source)

      range = ranges.fetch(node.object_id)
      source.byteslice(range.start_offset, range.length)
    end

    assert_equal ["\"値\"", "'ok'"], quoted_slices

    spans = fallback.block_spans
    assert_equal 1, spans.length
    assert_equal "|+", source.byteslice(spans.first.indicator_offset, 2)
    assert_equal 5, spans.first.span_end_line
  end

  def test_rejects_multiple_documents
    document = Yamlfmt::Document.new("one: 1\n")
    multi = "---\none: 1\n---\ntwo: 2\n"

    assert_raises(Yamlfmt::UnsupportedFileError) do
      Yamlfmt::PsychFallback.new(multi, path: "multi.yml", lines: document.lines)
    end
  end
end
