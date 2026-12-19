class IconsController < ApplicationController
  include CrossOriginReads
  include PublicHttpCaching
  include VisitMap

  allow_unauthenticated_access
  allow_cross_origin_reads
  allow_visit_map only: :show

  def index
    @icons = Icon.published.with_attached_image.order(:name)

    respond_to do |format|
      format.html
      format.json do
        render_public_json { { icons: @icons.map { |icon| IconSerializer.new(icon, urls: self).summary } } }
      end
    end
  end

  def show
    @icon = find_icon

    respond_to do |format|
      format.html do
        @upcoming_visits = @icon.visits.publicly_listed.upcoming.includes(:parish)
        @past_visits = @icon.visits.publicly_listed.past.includes(:parish).limit(IconSerializer::PAST_VISIT_LIMIT)
        @testimonies = @icon.testimonies.publicly_visible
        @testimony = Testimony.new(icon: @icon)
        @map_stops = IconSerializer.new(@icon, urls: self).journey.select { |stop| stop[:point] }
        # The language chosen for the "Embed this" snippets; nil leaves it
        # to each visitor's browser.
        @embed_locale = Localization.parse(params[:embed_locale])
      end
      format.json { render_public_json { IconSerializer.new(@icon, urls: self).detail } }
    end
  end

  private

  # Unpublished icons are 404 to everyone, except that the icon's managers
  # may preview the HTML page.
  def find_icon
    icon = Icon.find_by!(slug: params[:id])
    return icon if icon.published?
    return icon if request.format.html? && authenticated? && Current.user.can_manage_icon?(icon)
    raise ActiveRecord::RecordNotFound
  end
end
