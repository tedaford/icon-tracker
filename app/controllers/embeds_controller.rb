# Read-only view of an icon's upcoming visits, meant to be framed by
# parish websites. Only this controller relaxes framing: any site may embed
# it, while every other page refuses to be framed.
class EmbedsController < ApplicationController
  UPCOMING_LIMIT = 12

  allow_unauthenticated_access
  layout "embed"

  content_security_policy do |policy|
    policy.frame_ancestors "*"
  end
  after_action :allow_framing

  def show
    @icon = Icon.published.find_by!(slug: params[:id])
    @visits = @icon.visits.publicly_listed.upcoming.includes(:parish).limit(UPCOMING_LIMIT)
  end

  private

  def allow_framing
    response.headers.delete("X-Frame-Options")
  end
end
