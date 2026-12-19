# Read-only view of an icon's upcoming visits, meant to be framed by
# parish websites. Only this controller relaxes framing: any site may embed
# it, while every other page refuses to be framed.
#
# `?map=1` adds a compact map of the listed visits above the list. It is
# opt-in so that existing embeds stay light (the map library is several
# hundred kilobytes) and keep the height their hosts gave them.
class EmbedsController < ApplicationController
  include VisitMap
  include PublicHttpCaching

  UPCOMING_LIMIT = 12

  allow_unauthenticated_access
  skip_locale_cookie
  layout "embed"

  content_security_policy do |policy|
    policy.frame_ancestors "*"
  end
  allow_visit_map(opaque_origin_workers: true) { show_map? }
  after_action :allow_framing

  def show
    @icon = Icon.published.find_by!(slug: params[:id])
    @visits = @icon.visits.publicly_listed.upcoming.includes(:parish).limit(UPCOMING_LIMIT)
    @map_stops = IconSerializer.new(@icon, urls: self).journey(upcoming_only: true, limit: UPCOMING_LIMIT).select { |stop| stop[:point] } if show_map?
    render_private_html_revalidated
  end

  private

  def show_map? = params[:map] == "1"

  def allow_framing
    response.headers.delete("X-Frame-Options")
  end
end
