class CreateSiteSettings < ActiveRecord::Migration[8.1]
  def change
    # A single row of site-wide switches that admins can flip at runtime,
    # without a redeploy (see SiteSetting.current).
    create_table :site_settings do |t|
      t.boolean :geocoding_enabled, null: false, default: true
      t.text :geocoding_disabled_reason
      t.timestamps
    end
  end
end
