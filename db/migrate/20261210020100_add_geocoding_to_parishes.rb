# Map locations for parishes.
#
# latitude/longitude (existing) is the parish building. It is public only
# once a visit's details are public.
#
# city_latitude/city_longitude is the point of the parish's city, geocoded
# from city, region and country alone (never derived from the parish
# coordinates), so it reveals nothing beyond the public location label. The
# map plots it while a visit's details are hidden.
#
# The *_manual flags record that an editor placed a point by hand: the
# geocoder never overwrites it. geocoding_* columns show the last lookup's
# outcome in /manage/parishes; geocoded_query is the address the stored
# result came from, so an unchanged address is not looked up again.
class AddGeocodingToParishes < ActiveRecord::Migration[8.1]
  def change
    change_table :parishes, bulk: true do |t|
      t.decimal :city_latitude, precision: 9, scale: 6
      t.decimal :city_longitude, precision: 9, scale: 6
      t.boolean :location_manual, null: false, default: false
      t.boolean :city_location_manual, null: false, default: false
      t.string :geocoding_status
      t.string :geocoding_message
      t.string :geocoded_query
      t.datetime :geocoded_at
    end
  end
end
