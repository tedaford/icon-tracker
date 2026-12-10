class TestimoniesController < ApplicationController
  include TurnstileVerification

  allow_unauthenticated_access
  rate_limit to: 5, within: 10.minutes, only: :create,
    with: -> { redirect_to icon_path(params[:icon_id]), alert: "Too many submissions. Please try again later." }

  before_action :require_html, :set_icon

  def create
    # Honeypot: people never see the field, so anything in it is a bot.
    # Pretend success so the bot learns nothing.
    return redirect_to(icon_path(@icon), notice: submitted_notice) if params[:website].present?

    @testimony = @icon.testimonies.new(testimony_params.merge(status: "pending"))
    @testimony.visit = visit_from_params

    unless turnstile_passed?
      @testimony.errors.add(:base, "We could not verify that you are not a robot. Please try again.")
      return render :new, status: :unprocessable_entity
    end

    if @testimony.save
      redirect_to icon_path(@icon), notice: submitted_notice
    else
      render :new, status: :unprocessable_entity
    end
  end

  private

  # A plain HTML form; there is no API for submitting testimonies.
  def require_html
    head :not_acceptable unless request.format.html?
  end

  def set_icon
    @icon = Icon.published.find_by!(slug: params[:icon_id])
  end

  def testimony_params
    params.expect(testimony: %i[body display_name contact consent_to_publish])
  end

  # Only visits the public can see may be referenced.
  def visit_from_params
    id = params.dig(:testimony, :visit_id).presence
    @icon.visits.publicly_listed.find_by(id:) if id
  end

  def submitted_notice
    "Thank you. Your testimony was received and will appear after a moderator reviews it."
  end
end
