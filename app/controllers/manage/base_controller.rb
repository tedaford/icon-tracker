# Base for the management area. Sign-in is required (Authentication concern).
#
# Authorization rule: anything a user may not see or change responds with
# 404, never 403, so the management area does not reveal which records
# exist. Records are loaded through the models' `manageable_by` /
# `moderatable_by` scopes so that records outside the user's reach are
# simply not found.
module Manage
  class BaseController < ApplicationController
    private

    def not_found!
      raise ActiveRecord::RecordNotFound
    end

    def require_admin!
      not_found! unless Current.user.admin?
    end

    def require_privileged!
      not_found! unless Current.user.privileged?
    end
  end
end
