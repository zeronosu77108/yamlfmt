# frozen_string_literal: true

require "test_helper"
require "json"

class PropertyTest < Minitest::Test
  DEFAULT_SEED = 20_260_927
  DEFAULT_CASES = 100
  VALUES = [
    "word", "two words", "日本語", "it's", "a,b", "a[b", "a]b", "a{b", "a}b",
    "yes", "no", "null", "1.0", "2025-12-01", "", " leading", "trailing ",
    "a # b", "a: b", "100% 完了", "\\path", 'a "quote"'
  ].freeze
  MUTATION_CORPUS = [
    "name: 'value'\nitems: ['one', 'two']\n",
    "root:\n  item: \"日本語\" # comment\n\n",
    "body: |\n  text\nname: 'ok'\n",
    "mapping: {'a': 'b'}\r\n"
  ].freeze
  MUTATION_CHARS = ["a", "'", '"', "#", ":", "[", "]", "{", "}", "&", "*", "!", " ", "\n", "\r", "\t", "日"].freeze

  def test_generated_yaml_preserves_values_comments_and_reaches_a_fixed_point
    seed = Integer(ENV.fetch("YAMLFMT_FUZZ_SEED", DEFAULT_SEED))
    cases = Integer(ENV.fetch("YAMLFMT_FUZZ_CASES", DEFAULT_CASES))

    cases.times do |index|
      source, expected, comments, ending = generate_case(Random.new(seed + index), index)
      label = "seed=#{seed} case=#{index} source=#{source.inspect}"

      begin
        result = Yamlfmt::Processor.new.call(source, path: "generated.yml")
        formatted = result.formatted_source

        assert_equal [expected], Psych.safe_load_stream(formatted, aliases: true), label
        comments.each { |comment| assert_equal 1, formatted.scan(comment).length, label }
        assert_equal formatted, Yamlfmt::Processor.new.call(formatted, path: "generated.yml").formatted_source, label

        if ending == "\r\n"
          refute_match(/(?<!\r)\n/, formatted, label)
        else
          refute_includes formatted, "\r", label
        end
      rescue Minitest::Assertion
        raise
      rescue => error
        raise error.class, "#{label}: #{error.message}", error.backtrace
      end
    end
  end

  def test_mutated_yaml_returns_a_result_or_a_domain_error
    seed = Integer(ENV.fetch("YAMLFMT_FUZZ_SEED", DEFAULT_SEED))
    cases = Integer(ENV.fetch("YAMLFMT_FUZZ_CASES", DEFAULT_CASES))
    random = Random.new(seed)

    cases.times do |index|
      source = mutate(random)
      label = "seed=#{seed} case=#{index} source=#{source.inspect}"

      begin
        result = Yamlfmt::Processor.new.call(source, path: "mutated.yml")
        assert_instance_of Yamlfmt::Processor::Result, result, label
      rescue Yamlfmt::Error
        # Malformed or unsupported YAML is an expected result of mutation.
      rescue Minitest::Assertion
        raise
      rescue => error
        raise error.class, "#{label}: #{error.message}", error.backtrace
      end
    end
  end

  private

  def generate_case(random, index)
    ending = random.rand(2).zero? ? "\n" : "\r\n"
    comments = ["# marker_#{index}_header"]
    lines = ["#{comments.first}  ", "root:"]
    expected_root = {}

    random.rand(1..5).times do |number|
      key = "item#{number}"
      value = random_value(random)
      comment = "# marker_#{index}_#{key}"
      expected_root[key] = value
      comments << comment
      lines << "  #{key}: #{quote(value, random)} #{comment}#{trailing_space(random)}"
      lines << " " if random.rand(3).zero?
    end

    list = Array.new(random.rand(1..4)) { random_value(random) }
    expected_root["list"] = list
    lines << "  list: [#{list.map { |value| quote(value, random) }.join(", ")}]"

    mapping = {"first" => random_value(random), "second" => random_value(random)}
    expected_root["mapping"] = mapping
    pairs = mapping.map { |key, value| "#{quote(key, random)}: #{quote(value, random)}" }
    lines << "  mapping: {#{pairs.join(", ")}}"

    if random.rand(2).zero?
      append_random_block_scalar(lines, expected_root, random, ending)
    end

    lines << "" if random.rand(3).zero?
    lines << "" if random.rand(4).zero?
    source = lines.join(ending)
    source += ending unless random.rand(4).zero?
    expected = Psych.safe_load_stream(source, aliases: true).first
    [source, expected, comments, ending]
  end

  def append_random_block_scalar(lines, expected_root, random, _ending)
    header = ["|", "|-", "|+", ">", ">-", ">+"].sample(random:)
    lines << "  body: #{header}#{trailing_space(random)}"
    lines << "    first 日本語#{trailing_space(random)}"
    random.rand(0..2).times { lines << "" }
    lines << "    second" if random.rand(2).zero?
    random.rand(0..2).times { lines << (random.rand(2).zero? ? "" : "  ") }
    expected_root["body"] = nil
  end

  def random_value(random)
    return VALUES.sample(random:) unless random.rand(4).zero?

    "word#{random.rand(10_000)} 日本語"
  end

  def quote(value, random)
    if random.rand(2).zero?
      "'#{value.gsub("'", "''")}'"
    else
      JSON.generate(value)
    end
  end

  def trailing_space(random)
    random.rand(3).zero? ? " \t" : ""
  end

  def mutate(random)
    source = MUTATION_CORPUS.sample(random:).dup

    random.rand(1..3).times do
      offset = random.rand(0..source.length)
      character = MUTATION_CHARS.sample(random:)

      case random.rand(3)
      when 0 then source.insert(offset, character)
      when 1 then source.slice!(offset) if offset < source.length
      when 2 then source[offset] = character if offset < source.length
      end
    end

    source
  end
end
