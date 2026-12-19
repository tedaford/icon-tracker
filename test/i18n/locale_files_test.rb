require "test_helper"

# Every English string has a Russian one and the other way round, with the
# same %{placeholders}. Plural forms count as one string: English has
# one/other, Russian needs one/few/many/other.
class LocaleFilesTest < ActiveSupport::TestCase
  LOCALES_DIR = Rails.root.join("config/locales")
  PLURAL_KEYS = %w[zero one two few many other].freeze
  RUSSIAN_PLURALS = %w[one few many other].freeze

  def self.pairs
    Dir[LOCALES_DIR.join("**/*.yml")].filter_map do |path|
      next unless path.end_with?("en.yml")
      [ path, path.delete_suffix("en.yml") + "ru.yml" ]
    end
  end

  # { "a.b.c" => "text" or { "one" => ..., "other" => ... } }
  def flatten(hash, prefix = nil, into = {})
    hash.each do |key, value|
      path = [ prefix, key ].compact.join(".")
      if value.is_a?(Hash) && !plural?(value)
        flatten(value, path, into)
      else
        into[path] = value
      end
    end
    into
  end

  def plural?(hash) = hash.any? && hash.keys.all? { |key| key.to_s.in?(PLURAL_KEYS) } && hash.key?("other")

  def placeholders(value)
    Array(value.is_a?(Hash) ? value.values : value).flat_map { |text| text.to_s.scan(/%\{(\w+)\}/) }.flatten.to_set - [ "count" ]
  end

  test "every English locale file has a Russian twin" do
    self.class.pairs.each do |english, russian|
      assert File.exist?(russian), "missing #{Pathname(russian).relative_path_from(Rails.root)}"
    end
  end

  pairs.each do |english_path, russian_path|
    name = Pathname(english_path).relative_path_from(LOCALES_DIR).to_s

    test "#{name} and its Russian twin have the same keys and placeholders" do
      skip "no Russian file" unless File.exist?(russian_path)

      english = flatten(YAML.load_file(english_path).fetch("en"))
      russian = flatten(YAML.load_file(russian_path).fetch("ru"))

      assert_empty english.keys - russian.keys, "missing in Russian"
      assert_empty russian.keys - english.keys, "only in Russian"
      english.each do |key, value|
        next unless russian.key?(key)
        assert_equal placeholders(value), placeholders(russian[key]), "placeholders of #{key}"
        if value.is_a?(Hash)
          assert_equal RUSSIAN_PLURALS, russian[key].keys.sort_by { |form| RUSSIAN_PLURALS.index(form) || 9 }.intersection(RUSSIAN_PLURALS),
            "#{key} needs the Russian plural forms one, few, many and other"
        end
        assert russian[key].present?, "#{key} is blank in Russian"
      end
    end
  end
end
