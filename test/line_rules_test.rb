# frozen_string_literal: true

require "test_helper"

class LineRulesTest < Minitest::Test
  def test_removes_spaces_and_tabs_at_line_endings
    source = "日本語: value  \nnext: value\t\r\n"

    assert_equal "日本語: value\nnext: value\r\n", format_source(source, only: "trailing-whitespace")
  end

  def test_compresses_internal_and_leading_blank_lines
    source = "\n\nfirst: value\n \n  \nsecond: value\n\n"

    assert_equal "\nfirst: value\n \nsecond: value\n\n", format_source(source, only: "blank-lines")
    assert_equal "first: value\nsecond: value\n\n", format_source(source, only: "blank-lines", config: {max: 0})
  end

  def test_preserves_blank_lines_inside_multiline_quoted_scalars
    source = "key: \"first\n\n\n  last\"\n\n\nother: value\n"
    expected = "key: \"first\n\n\n  last\"\n\nother: value\n"
    rule = Yamlfmt::Rule::BlankLines.new

    result = Yamlfmt::Processor.new.call(source, rules: [rule])

    assert_equal expected, result.formatted_source
  end

  def test_adds_a_final_newline_using_the_existing_style
    source = "first: value\r\nsecond: value"

    assert_equal "first: value\r\nsecond: value\r\n", format_source(source, only: "final-newline")
  end

  def test_removes_extra_final_lines
    source = "first: value\n \n\n"

    assert_equal "first: value\n", format_source(source, only: "final-newline")
  end

  def test_preserves_an_empty_file_and_clears_a_whitespace_only_file
    assert_equal "", format_source("", only: "final-newline")
    assert_equal "", format_source("  \n", only: "final-newline")
  end

  def test_formats_outside_block_scalars_while_preserving_block_scalar_contents
    source = <<~YAML
      # 先頭コメント🎉  
      outside: value  


      literal: |  
        line one  


        # inside literal  
        line two\t


      folded: > # header comment  
        folded one  

        folded two  


      after: "done"  
    YAML
    expected = <<~YAML
      # 先頭コメント🎉
      outside: value

      literal: |
        line one  


        # inside literal  
        line two\t

      folded: > # header comment
        folded one  

        folded two  

      after: done
    YAML

    assert_equal expected, format_source(source)
  end

  def test_preserves_trailing_blank_lines_for_keep_chomping_inside_and_at_eof
    mid_file = "kept: |+\n  hello\n\n\n# comment  \n\n\nnext: 1\n"
    assert_equal "kept: |+\n  hello\n\n\n# comment\n\nnext: 1\n", format_source(mid_file)

    at_eof = "kept: |+\n  hello\n\n\n"
    assert_equal at_eof, format_source(at_eof)

    folded_eof = "kept: >+\n  hello\n\n\n"
    assert_equal folded_eof, format_source(folded_eof)
  end

  def test_preserves_more_indented_space_only_lines_in_block_scalars
    source = "a: |\n  hello\n    \n\n\nb: |1\n  world\n  \n\n\nc: 1\n\n"
    expected = "a: |\n  hello\n    \n\nb: |1\n  world\n  \n\nc: 1\n"

    assert_equal expected, format_source(source)

    eof_source = "a: |\n  hello\n    \n\n"
    assert_equal "a: |\n  hello\n    \n", format_source(eof_source)
  end

  def test_handles_empty_block_scalars_and_chomped_indented_blank_lines
    assert_equal "a: |\n\nb: 1\n", format_source("a: |\n\n\nb: 1\n")
    assert_equal "a: |+\n\n\nb: 1\n", format_source("a: |+\n\n\nb: 1\n")
    assert_equal "a: |\n  hello\n\nb: 1\n", format_source("a: |\n  hello\n  \n  \nb: 1\n")
    assert_equal "a: |\n  x\n  \t\n\nb: 1\n", format_source("a: |\n  x\n  \t\n  \n  \nb: 1\n")
    assert_equal "a: |2\n  \t\n\nb: 1\n", format_source("a: |2\n  \t\n\n\nb: 1\n")
  end

  def test_handles_final_newline_at_eof_across_block_scalar_chomping_modes
    assert_equal "a: |-\n  hello  \n", format_source("a: |-\n  hello  ")
    assert_equal "a: >-\n  hello  \n", format_source("a: >-\n  hello  ")
    assert_equal "a: |\n", format_source("a: |  ")
    assert_equal "a: |+\n", format_source("a: |+")
    assert_equal "a: |\n  hello\n", format_source("a: |\n  hello\n\n\n")
    assert_equal "a: |-\n  hello\n", format_source("a: |-\n  hello\n\n\n")
    assert_equal "a: |+\n  hello\n", format_source("a: |+\n  hello\n  ")

    # Adding a final newline to non-empty unterminated clip/keep block scalars would alter the YAML value.
    assert_equal "a: |\n  hello", format_source("a: |\n  hello")
    assert_equal "a: |+\n  hello", format_source("a: |+\n  hello")
    assert_equal "a: >\n  hello", format_source("a: >\n  hello")
    assert_equal "a: |\n  hello\n   ", format_source("a: |\n  hello\n   ")
  end

  def test_handles_crlf_tagged_sequence_and_explicit_key_block_scalars
    crlf = "a: |+  \r\n  hello  \r\n\r\n\r\nb: \"ok\"  \r\n\r\n"
    assert_equal "a: |+\r\n  hello  \r\n\r\n\r\nb: ok\r\n", format_source(crlf)

    complex = "items:\n  - !!str\n    # tag comment  \n    |-\n    item  \n\n\n? |\n  key  \n: |\n  val  \n\n"
    expected = "items:\n  - !!str\n    # tag comment\n    |-\n    item  \n\n? |\n  key  \n: |\n  val  \n"
    assert_equal expected, format_source(complex)
  end

  def test_preserves_escaped_trailing_spaces_in_double_quoted_scalars
    source = "v: \"hello\\ \n  world\"\nx: \"hello\"\n"
    expected = "v: \"hello\\ \n  world\"\nx: hello\n"

    assert_equal expected, format_source(source)
  end

  def test_removes_unescaped_trailing_spaces_after_escaped_spaces_in_double_quoted_scalars
    source = "key: \"hello\\  \n  last\"\n"

    assert_equal "key: \"hello\\ \n  last\"\n", format_source(source, only: "trailing-whitespace")
  end

  def test_removes_trailing_spaces_inside_double_quoted_scalars
    source = "key: \"first  \n  second\"\n"

    assert_equal "key: \"first\n  second\"\n", format_source(source, only: "trailing-whitespace")
  end

  def test_all_line_rules_are_idempotent_together
    source = "\n\nfirst: value  \n \n  \nsecond: value\t"
    formatted = format_source(source)

    assert_equal "\nfirst: value\n\nsecond: value\n", formatted
    assert_equal formatted, format_source(formatted)
  end

  private

  def format_source(source, only: nil, config: {})
    document = Yamlfmt::Document.new(source)
    rules = if only
      [[Yamlfmt::Rule::Registry.fetch(only), config]]
    else
      Yamlfmt::Rule::Registry.rules.map { |rule| [rule, {}] }
    end
    findings = rules.flat_map { |rule, rule_config| rule.new(rule_config).call(document) }
    Yamlfmt::Corrector.new.call(source, findings)
  end
end
