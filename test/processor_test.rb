# frozen_string_literal: true

require "test_helper"

class ProcessorTest < Minitest::Test
  def test_applies_all_rules_and_validates_the_result
    source = "# comment  \nname: \"value\"\n  \n \nnext: \"yes\""
    result = Yamlfmt::Processor.new.call(source, path: "example.yml")

    assert_equal "# comment\nname: value\n\nnext: \"yes\"\n", result.formatted_source
    assert result.changed?

    second_result = Yamlfmt::Processor.new.call(result.formatted_source, path: "example.yml")
    refute second_result.changed?
  end

  def test_runs_line_and_ast_rules_on_block_scalar_files_without_warnings
    source = "name: \"value\"  \n\n\nbody: |  \n  text  \n\n\n  more  \n\n\nfooter: 'ok'"
    result = Yamlfmt::Processor.new.call(source, path: "example.yml")

    assert_equal "name: value\n\nbody: |\n  text  \n\n\n  more  \n\nfooter: ok\n", result.formatted_source
    assert_empty result.warnings

    second_result = Yamlfmt::Processor.new.call(result.formatted_source, path: "example.yml")
    refute second_result.changed?
  end
end
