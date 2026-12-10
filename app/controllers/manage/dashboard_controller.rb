module Manage
  class DashboardController < BaseController
    def show
      user = Current.user
      @icons = Icon.manageable_by(user).order(:name)
      @parishes = user.parishes.alphabetical
      @all_parishes_count = Parish.manageable_by(user).count if user.privileged?
      @upcoming_visits = Visit.manageable_by(user).upcoming.includes(:icon, :parish).limit(10)
      @pending_testimonies_count = Testimony.moderatable_by(user).pending.count
    end
  end
end
