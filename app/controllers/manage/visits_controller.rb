module Manage
  # Visits are created by admins and guardians (for icons they manage).
  # Priests edit visits hosted by their own parishes but may not move them
  # to another icon or parish, and may not create or delete visits.
  class VisitsController < BaseController
    SCHEDULE_ATTRIBUTES = %i[starts_on ends_on status schedule notes details_public_at publish_details_now].freeze
    PLACEMENT_ATTRIBUTES = %i[icon_id parish_id].freeze

    before_action :require_privileged!, only: %i[new create]
    before_action :set_visit, only: %i[edit update destroy]
    before_action :require_icon_manager!, only: :destroy

    def index
      visits = Visit.manageable_by(Current.user).includes(:icon, :parish)
      @upcoming_visits = visits.upcoming
      @past_visits = visits.past
    end

    def new
      @visit = Visit.new(status: "tentative")
      if params[:icon_id].present?
        @visit.icon = Icon.manageable_by(Current.user).find_by(id: params[:icon_id])
      end
      load_choices
    end

    def create
      attributes = visit_params(full: true)
      ensure_manageable_icon!(attributes[:icon_id])
      @visit = Visit.new(attributes)

      if @visit.save
        redirect_to manage_visits_path, notice: t(".notice")
      else
        load_choices
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      load_choices
      load_versions
    end

    def update
      attributes = visit_params(full: can_place_visit?)
      ensure_manageable_icon!(attributes[:icon_id]) if attributes.key?(:icon_id)

      if @visit.update(attributes)
        redirect_to edit_manage_visit_path(@visit), notice: t(".notice")
      else
        load_choices
        load_versions
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      @visit.destroy!
      redirect_to manage_visits_path, notice: t(".notice"), status: :see_other
    end

    private

    def set_visit
      @visit = Visit.manageable_by(Current.user).find(params[:id])
      # Captured before any changes so a failed update still shows the
      # stored visit in the page header.
      @heading = @visit.icon.translated(:name)
      @subheading = "#{@visit.date_range_label} · #{@visit.parish.name}"
    end

    # Changing a visit's icon or parish, and deleting it, belongs to whoever
    # manages the icon (admins, its guardians), not to the host parish.
    def can_place_visit?
      Current.user.can_manage_icon?(@visit.icon)
    end
    helper_method :can_place_visit?

    def require_icon_manager!
      not_found! unless can_place_visit?
    end

    # A visit may only be created for, or moved to, an icon the user manages.
    # A blank icon is left to the model's presence validation.
    def ensure_manageable_icon!(icon_id)
      Icon.manageable_by(Current.user).find(icon_id) if icon_id.present?
    end

    def load_choices
      @icons = Icon.manageable_by(Current.user).order(:name)
      @parishes = Parish.alphabetical
    end

    def load_versions
      @versions = @visit.versions.reorder(created_at: :desc, id: :desc).limit(10)
    end

    def visit_params(full:)
      permitted = full ? PLACEMENT_ATTRIBUTES + SCHEDULE_ATTRIBUTES : SCHEDULE_ATTRIBUTES
      params.expect(visit: permitted)
    end
  end
end
