require "test_helper"

# A lookup stores outcome codes; Parish#geocoding_message says them in the
# interface language.
class ParishGeocodingMessageTest < ActiveSupport::TestCase
  setup { @parish = parishes(:st_nicholas) }

  def shown(stored, locale)
    @parish.geocoding_message = stored
    I18n.with_locale(locale) { @parish.geocoding_message }
  end

  test "everything found" do
    stored = "parish_found:census city_found:openstreetmap"

    assert_equal "Found the parish (US Census Bureau) and the city (OpenStreetMap).", shown(stored, :en)
    assert_equal "Найдено на карте: приход (Бюро переписи населения США) и город (OpenStreetMap).", shown(stored, :ru)
  end

  test "partly found" do
    stored = "city_found:openstreetmap address_not_found"

    assert_equal "Found the city (OpenStreetMap). Not set: the street address was not found.", shown(stored, :en)
    assert_equal "Найдено на карте: город (OpenStreetMap). Не отмечено на карте: приход (адрес не найден).", shown(stored, :ru)
  end

  test "nothing found" do
    stored = "no_address city_not_found"

    assert_equal "Not set: no street address was given, so the parish has no pin of its own and the city was not found.",
      shown(stored, :en)
    assert_equal "Не отмечено на карте: приход (адрес не указан, поэтому своей отметки у прихода нет) и город (не найден).",
      shown(stored, :ru)
  end

  test "a service error and older sentences are shown as stored" do
    assert_equal "Timed out contacting nominatim.openstreetmap.org", shown("Timed out contacting nominatim.openstreetmap.org", :ru)
    assert_equal "Found the parish (OpenStreetMap).", shown("Found the parish (OpenStreetMap).", :ru)
    assert_equal "city_found:elsewhere", shown("city_found:elsewhere", :en), "an unknown code is not translated"
    assert_nil shown(nil, :ru)
  end

  test "a lookup stores codes, not sentences" do
    geocoder = Struct.new(:address_result, :city_result) do
      def locate_address(**) = address_result
      def locate_city(**) = city_result
    end
    result = Struct.new(:latitude, :longitude, :source)
    @parish.update_columns(location_manual: false, city_location_manual: false)

    @parish.geocode!(geocoder: geocoder.new(result.new(30.1, -85.6, "census"), nil), force: true)

    assert_equal "partial", @parish.geocoding_status
    assert_equal "parish_found:census city_not_found", @parish[:geocoding_message]
    assert_equal "Found the parish (US Census Bureau). Not set: the city was not found.", @parish.geocoding_message
  end
end
