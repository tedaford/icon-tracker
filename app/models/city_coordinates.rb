# City-level map coordinates for a parish's city, used for visits whose
# details are not public yet (the map must not reveal the parish itself).
#
# SPIKE STUB: a fixed table covering the development seeds. The real data
# (geocoded city_latitude/city_longitude on the parish) comes with the
# geocoding work; delete this module then. Tests swap `lookup` for a lambda
# and restore it afterwards, like TurnstileVerification.verifier.
module CityCoordinates
  # The seed parishes' towns (the points the geocoding branch seeds too).
  TABLE = {
    [ "Springfield", "IL", "US" ] => [ 39.799018, -89.643958 ],
    [ "Riverton", "WY", "US" ] => [ 43.024725, -108.380727 ],
    [ "Lakeside", "ON", "CA" ] => [ 43.201905, -81.025164 ]
  }.freeze

  # Returns [latitude, longitude] for the parish's city, or nil if unknown.
  mattr_accessor :lookup, default: ->(parish) { TABLE[[ parish.city, parish.region.to_s, parish.country ]] }

  def self.call(parish) = lookup.call(parish)
end
