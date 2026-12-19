require "test_helper"

class LocalizationAcceptLanguageTest < ActiveSupport::TestCase
  def pick(header) = Localization.from_accept_language(header, %i[en ru])

  test "takes the highest quality language we have" do
    assert_equal :ru, pick("ru")
    assert_equal :ru, pick("ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7")
    assert_equal :en, pick("en-US,en;q=0.9,ru;q=0.8")
    assert_equal :ru, pick("en;q=0.5, ru;q=0.9")
    assert_equal :ru, pick("de-DE, ru;q=0.5")
    assert_equal :en, pick("RU;q=0.4, EN-gb;q=0.6")
  end

  test "keeps header order between equal qualities" do
    assert_equal :ru, pick("ru, en")
    assert_equal :en, pick("en, ru")
  end

  test "refuses q=0 and ignores what it cannot use" do
    assert_nil pick("ru;q=0")
    assert_nil pick("de, fr;q=0.8")
    assert_nil pick("")
    assert_nil pick(nil)
    assert_nil pick("*")
    assert_equal :ru, pick("ru;q=abc")
  end
end
