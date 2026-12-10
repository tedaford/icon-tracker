module Manage
  # Parishes are shared reference data maintained by admins and guardians.
  # Priests have no access (404), including the index.
  class ParishesController < BaseController
    before_action :require_privileged!
    before_action :set_parish, only: %i[edit update destroy]

    def index
      @parishes = Parish.manageable_by(Current.user).alphabetical
    end

    def new
      @parish = Parish.new
    end

    def create
      @parish = Parish.new(parish_params)

      if @parish.save
        redirect_to manage_parishes_path, notice: "Parish created."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      if @parish.update(parish_params)
        redirect_to manage_parishes_path, notice: "Parish updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      if @parish.destroy
        redirect_to manage_parishes_path, notice: "Parish deleted.", status: :see_other
      else
        redirect_to manage_parishes_path, alert: @parish.errors.full_messages.to_sentence, status: :see_other
      end
    end

    private

    def set_parish
      @parish = Parish.manageable_by(Current.user).find(params[:id])
    end

    def parish_params
      params.expect(parish: %i[name jurisdiction address city region country website
                               latitude longitude location_manual
                               city_latitude city_longitude city_location_manual geocode_again])
    end
  end
end
