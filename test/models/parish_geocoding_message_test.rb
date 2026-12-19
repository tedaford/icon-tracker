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

  test "a failed lookup says why in the reader's language" do
    @parish.geocoding_status = "failed"

    assert_equal "The address lookup service did not answer in time. Please try again later.", shown("failed:timeout", :en)
    assert_equal "Служба поиска адресов не ответила вовремя. Попробуйте ещё раз позже.", shown("failed:timeout", :ru)
    assert_equal "Не удалось связаться со службой поиска адресов. Попробуйте ещё раз позже.", shown("failed:unreachable", :ru)
    assert_equal "Служба поиска адресов ответила ошибкой. Попробуйте ещё раз позже.", shown("failed:http_error", :ru)
    assert_equal "Не удалось прочитать ответ службы поиска адресов. Попробуйте ещё раз позже.", shown("failed:unreadable", :ru)
    assert_equal "При поиске адреса что-то пошло не так. Попробуйте ещё раз позже.", shown("failed:gremlins", :ru),
      "an unknown reason gets the general message"
  end

  test "an older failure's technical message is never shown" do
    @parish.geocoding_status = "failed"

    assert_equal "Something went wrong while looking up the address. Please try again later.",
      shown("Timed out contacting nominatim.openstreetmap.org", :en)
    assert_equal "При поиске адреса что-то пошло не так. Попробуйте ещё раз позже.",
      shown("Could not reach geocoding.geo.census.gov (SocketError)", :ru)
  end

  test "a failed lookup stores the reason code and logs the detail" do
    error = Geocoder::Error.new("Could not reach nominatim.openstreetmap.org (SocketError)", reason: :unreachable)
    log = StringIO.new
    previous_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)

    @parish.record_geocoding_failure!(error)

    assert_equal "failed", @parish.reload.geocoding_status
    assert_equal "failed:unreachable", @parish[:geocoding_message]
    assert_match "Could not reach nominatim.openstreetmap.org (SocketError)", log.string
    assert_match "parish #{@parish.id}", log.string
  ensure
    Rails.logger = previous_logger
  end

  test "older sentences are shown as stored" do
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
