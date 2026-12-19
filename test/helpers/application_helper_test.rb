require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  def label(zone, locale)
    I18n.with_locale(locale) { time_zone_label(ActiveSupport::TimeZone[zone]) }
  end

  test "a zone is named the same whether configured by Rails name or tz name" do
    assert_equal "Eastern Time (US & Canada)", label("Eastern Time (US & Canada)", :en)
    assert_equal "Eastern Time (US & Canada)", label("America/New_York", :en)
    assert_equal "восточное время (США и Канада)", label("Eastern Time (US & Canada)", :ru)
    assert_equal "восточное время (США и Канада)", label("America/New_York", :ru)
  end

  test "US and Canadian zones read naturally in Russian" do
    assert_equal "центральное время (США и Канада)", label("Central Time (US & Canada)", :ru)
    assert_equal "горное время (США и Канада)", label("America/Denver", :ru)
    assert_equal "тихоокеанское время (США и Канада)", label("Pacific Time (US & Canada)", :ru)
    assert_equal "атлантическое время (Канада)", label("Atlantic Time (Canada)", :ru)
    assert_equal "Аляска", label("Alaska", :ru)
  end

  test "Russian zones are named by their time, whichever city was configured" do
    assert_equal "московское время", label("Moscow", :ru)
    assert_equal "московское время", label("St. Petersburg", :ru)
    assert_equal "Moscow time", label("Europe/Moscow", :en)
    assert_equal "екатеринбургское время", label("Ekaterinburg", :ru)
    assert_equal "владивостокское время", label("Asia/Vladivostok", :ru)
  end

  test "UTC is UTC in both languages" do
    assert_equal "UTC", label("UTC", :en)
    assert_equal "UTC", label("Etc/UTC", :ru)
  end

  test "a zone with no translation falls back to its Rails name" do
    assert_equal "Berlin", label("Berlin", :ru)
    assert_equal "Berlin", label("Europe/Berlin", :en)
    assert_equal "Quito", label("Quito", :ru), "the configured name wins over another name for the same zone"
    assert_equal "Auckland", label("Pacific/Auckland", :ru), "a tz name is shown by its Rails name"
  end
end
