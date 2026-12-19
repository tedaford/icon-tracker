class Admin::UsersController < Admin::BaseController
  HISTORY_LIMIT = 50

  before_action :set_user, only: %i[show update]
  before_action :forbid_self_change, only: :update

  def index
    @users = User.order(:role, :name).includes(:passkey_credentials, :auth_exception_granted_by)
  end

  def show
    @history = PaperTrail::Version.where(item_type: "User", item_id: @user.id)
      .order(created_at: :desc).limit(HISTORY_LIMIT)
    @actions = PaperTrail::Version.where(whodunnit: @user.id.to_s)
      .order(created_at: :desc).limit(HISTORY_LIMIT)
    @actors = User.where(id: (@history + @actions).filter_map(&:whodunnit)).index_by { |u| u.id.to_s }
  end

  def update
    if @user.update(params.expect(user: [ :role ]))
      redirect_to admin_user_path(@user), notice: t(".notice", name: @user.display_name, role: helpers.role_name(@user.role))
    else
      redirect_to admin_user_path(@user), alert: @user.errors.full_messages.to_sentence
    end
  end
end
