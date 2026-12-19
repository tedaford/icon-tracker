module Manage
  # Admins manage every icon; guardians edit the icons they steward.
  # Priests have no access (404).
  class IconsController < BaseController
    before_action :require_privileged!
    before_action :require_admin!, only: %i[new create destroy]
    before_action :set_icon, only: %i[edit update destroy]

    def index
      @icons = Icon.manageable_by(Current.user).order(:name)
    end

    def new
      @icon = Icon.new
    end

    def create
      @icon = Icon.new(icon_params)

      if @icon.save
        redirect_to edit_manage_icon_path(@icon), notice: t(".notice")
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      load_versions
    end

    def update
      @icon.assign_attributes(icon_params)
      @icon.image = nil if params[:remove_image] == "1" && icon_params[:image].blank?

      if @icon.save
        redirect_to edit_manage_icon_path(@icon), notice: t(".notice")
      else
        load_versions
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      if @icon.destroy
        redirect_to manage_icons_path, notice: t(".notice"), status: :see_other
      else
        redirect_to manage_icons_path, alert: @icon.errors.full_messages.to_sentence, status: :see_other
      end
    end

    private

    def set_icon
      @icon = Icon.manageable_by(Current.user).find_by!(slug: params[:id])
    end

    def load_versions
      @versions = @icon.versions.reorder(created_at: :desc, id: :desc).limit(10)
    end

    def icon_params
      params.expect(icon: %i[name slug summary history feast_days name_ru summary_ru history_ru feast_days_ru
                            public_contact published image])
    end
  end
end
