# Runtime emergency switches (currently: automatic geocoding). Changes are
# recorded by PaperTrail and take effect immediately, without a redeploy.
class Admin::SettingsController < Admin::BaseController
  before_action :set_setting

  def show
  end

  def update
    if @setting.update(setting_params)
      state = @setting.geocoding_enabled? ? "on" : "off"
      redirect_to admin_settings_path, notice: "Automatic location lookup is #{state}."
    else
      render :show, status: :unprocessable_entity
    end
  end

  private
    def set_setting
      @setting = SiteSetting.current
    end

    def setting_params
      params.expect(site_setting: %i[geocoding_enabled geocoding_disabled_reason])
    end
end
