# Looks up a parish's map points after it is created or its address changes
# (queued by Parish::Geocoding), so the editor's request never waits on a
# third-party service.
#
# One job at a time across all processes (Solid Queue concurrency limit),
# which together with Geocoder::Throttle keeps us within Nominatim's
# 1 request per second.
class GeocodeParishJob < ApplicationJob
  queue_as :default

  limits_concurrency to: 1, key: "geocoder", duration: 5.minutes

  discard_on ActiveJob::DeserializationError

  retry_on Geocoder::Error, wait: :polynomially_longer, attempts: 3 do |job, error|
    job.arguments.first.record_geocoding_failure!(error)
  end

  def perform(parish, force: false)
    return unless Geocoder.enabled?

    parish.geocode!(force:)
  end
end
