require "test_helper"
require_relative "../test_helpers/env_test_helper"

class TestimoniesControllerTest < ActionDispatch::IntegrationTest
  setup { @icon = icons(:pokrov) }

  def valid_params(**overrides)
    { testimony: { body: "We prayed the Akathist before the icon.", display_name: "Maria, Springfield",
                   contact: "maria@example.org", consent_to_publish: "1" }.merge(overrides) }
  end

  test "a submission is saved as pending and not shown publicly" do
    assert_difference -> { Testimony.count }, 1 do
      post icon_testimonies_path(@icon), params: valid_params
    end
    assert_redirected_to icon_path(@icon)

    testimony = Testimony.order(:id).last
    assert testimony.pending?
    assert_equal @icon, testimony.icon
    assert_equal "maria@example.org", testimony.contact
    assert_nil testimony.reviewed_by

    follow_redirect!
    assert_match "will appear after a moderator reviews it", response.body
    assert_no_match "We prayed the Akathist", response.body
    assert_no_match "maria@example.org", response.body

    get icon_path(@icon, format: :json)
    assert_no_match "We prayed the Akathist", response.body
  end

  test "the status cannot be chosen by the submitter" do
    post icon_testimonies_path(@icon), params: valid_params(status: "approved")
    assert Testimony.order(:id).last.pending?
  end

  test "once approved the testimony is shown, without the contact" do
    post icon_testimonies_path(@icon), params: valid_params
    Testimony.order(:id).last.review!(status: "approved", reviewer: users(:guardian))

    get icon_path(@icon)
    assert_match "We prayed the Akathist", response.body
    assert_match "Maria, Springfield", response.body
    assert_no_match "maria@example.org", response.body
  end

  test "consent is required" do
    assert_no_difference -> { Testimony.count } do
      post icon_testimonies_path(@icon), params: valid_params(consent_to_publish: "0")
    end
    assert_response :unprocessable_entity
    assert_select ".errors", text: /Consent to publish must be accepted/
  end

  test "a body is required" do
    assert_no_difference -> { Testimony.count } do
      post icon_testimonies_path(@icon), params: valid_params(body: "")
    end
    assert_response :unprocessable_entity
  end

  test "the honeypot silently drops bot submissions" do
    assert_no_difference -> { Testimony.count } do
      post icon_testimonies_path(@icon), params: valid_params.merge(website: "http://spam.example")
    end
    assert_redirected_to icon_path(@icon)
  end

  test "unpublished icons do not accept testimonies" do
    assert_no_difference -> { Testimony.count } do
      post icon_testimonies_path(icons(:iveron)), params: valid_params
    end
    assert_response :not_found
  end

  test "a testimony may reference a public visit of the same icon" do
    post icon_testimonies_path(@icon), params: valid_params(visit_id: visits(:past).id)
    assert_equal visits(:past), Testimony.order(:id).last.visit
  end

  test "cancelled or foreign visits are ignored" do
    visits(:past).update!(status: "cancelled")
    post icon_testimonies_path(@icon), params: valid_params(visit_id: visits(:past).id)
    assert_nil Testimony.order(:id).last.visit

    other = Icon.create!(name: "Other", slug: "other", published: true)
    post icon_testimonies_path(other), params: valid_params(visit_id: visits(:upcoming).id)
    assert_nil Testimony.order(:id).last.visit
  end

  test "the form has a honeypot and a consent checkbox, and no Turnstile by default" do
    get icon_path(@icon)
    assert_select "form[action=?]", icon_testimonies_path(@icon) do
      assert_select ".hp-field input[name=website][tabindex='-1']"
      assert_select "input[type=checkbox][name='testimony[consent_to_publish]'][required]"
      assert_select "[data-controller=turnstile]", count: 0
    end
  end

  test "Turnstile is verified when configured" do
    calls = []
    previous = TurnstileVerification.verifier
    TurnstileVerification.verifier = ->(token:, remote_ip:) { calls << token; token == "good-token" }

    with_env("TURNSTILE_SITE_KEY" => "site-key", "TURNSTILE_SECRET_KEY" => "secret") do
      get icon_path(@icon)
      assert_select "[data-controller=turnstile][data-turnstile-sitekey-value=site-key]"

      assert_no_difference -> { Testimony.count } do
        post icon_testimonies_path(@icon), params: valid_params
      end
      assert_response :unprocessable_entity
      assert_empty calls, "a missing token fails without calling Cloudflare"

      assert_no_difference -> { Testimony.count } do
        post icon_testimonies_path(@icon), params: valid_params.merge("cf-turnstile-response" => "bad-token")
      end
      assert_response :unprocessable_entity

      assert_difference -> { Testimony.count }, 1 do
        post icon_testimonies_path(@icon), params: valid_params.merge("cf-turnstile-response" => "good-token")
      end
      assert_equal %w[bad-token good-token], calls
    end
  ensure
    TurnstileVerification.verifier = previous
  end

  test "Turnstile verification fails closed on network errors" do
    with_env("TURNSTILE_SITE_KEY" => "site-key", "TURNSTILE_SECRET_KEY" => "secret") do
      original = Net::HTTP.method(:start)
      Net::HTTP.singleton_class.define_method(:start) { |*| raise SocketError, "offline" }
      assert_not TurnstileVerification.siteverify(token: "t", remote_ip: "127.0.0.1")
    ensure
      Net::HTTP.singleton_class.define_method(:start, original)
    end
  end
end
