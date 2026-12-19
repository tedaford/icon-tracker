require "test_helper"

class IconTranslationTest < ActiveSupport::TestCase
  setup { @icon = icons(:pokrov) }

  test "uses the Russian text in Russian when it is filled in" do
    @icon.name_ru = "Покровская икона Божией Матери"

    assert_equal "Покровская икона Божией Матери", I18n.with_locale(:ru) { @icon.translated(:name) }
    assert_equal @icon.name, I18n.with_locale(:en) { @icon.translated(:name) }
  end

  test "falls back to the English text when the Russian is blank" do
    @icon.summary_ru = " "

    assert_equal @icon.summary, I18n.with_locale(:ru) { @icon.translated(:summary) }
  end

  test "only translates the translated attributes" do
    assert_raises(ArgumentError) { @icon.translated(:slug) }
  end

  test "lists the filled-in translations" do
    assert_equal({}, @icon.translations)

    @icon.name_ru = "Покровская икона"
    assert_equal({ ru: { name: "Покровская икона" } }, @icon.translations)
  end
end
