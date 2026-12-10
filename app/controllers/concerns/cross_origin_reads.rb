# Lets any website read the public JSON endpoints with fetch(). Only JSON
# GET responses get the header; HTML pages and everything else stay
# same-origin. No credentials are allowed (the wildcard forbids them).
module CrossOriginReads
  extend ActiveSupport::Concern

  class_methods do
    def allow_cross_origin_reads(**options)
      after_action :set_cross_origin_read_headers, **options
    end
  end

  private

  def set_cross_origin_read_headers
    return unless request.get? || request.head?
    return unless request.format.json?

    response.headers["Access-Control-Allow-Origin"] = "*"
    response.headers["Access-Control-Allow-Methods"] = "GET"
  end
end
