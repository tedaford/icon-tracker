class IconsController < ApplicationController
  allow_unauthenticated_access

  def index
    @icons = Icon.published.order(:name)
  end
end
