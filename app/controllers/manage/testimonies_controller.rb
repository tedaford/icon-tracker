module Manage
  # Moderation queue. Users see only testimonies they may moderate
  # (Testimony.moderatable_by); anything else is a 404.
  class TestimoniesController < BaseController
    before_action :set_testimony, only: %i[approve reject]

    def index
      @status = params[:status].presence_in(Testimony::STATUSES)
      testimonies = Testimony.moderatable_by(Current.user).includes(:icon, :reviewed_by, visit: :parish)
      testimonies = testimonies.where(status: @status) if @status
      @testimonies = testimonies.in_order_of(:status, Testimony::STATUSES).order(created_at: :desc)
      @counts = Testimony.moderatable_by(Current.user).group(:status).count
    end

    def approve
      review("approved")
    end

    def reject
      review("rejected")
    end

    private

    def set_testimony
      @testimony = Testimony.moderatable_by(Current.user).find(params[:id])
    end

    # Flash messages: manage.testimonies.approve.notice / reject.notice.
    def review(status)
      @testimony.review!(status:, reviewer: Current.user)
      redirect_back_or_to manage_testimonies_path, notice: t(".notice"), status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_back_or_to manage_testimonies_path, status: :see_other,
        alert: t("manage.testimonies.review.failed", errors: @testimony.errors.full_messages.to_sentence)
    end
  end
end
