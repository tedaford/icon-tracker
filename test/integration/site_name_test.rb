require "test_helper"

class SiteNameTest < ActionDispatch::IntegrationTest
  def with_site_name(name)
    previous = Rails.configuration.x.site_name
    Rails.configuration.x.site_name = name
    yield
  ensure
    Rails.configuration.x.site_name = previous
  end

  test "the default site name is Icon Tracker" do
    assert_equal "Icon Tracker", Rails.configuration.x.site_name

    get root_path

    assert_select "title", "Traveling icons · Icon Tracker"
    assert_select "meta[name=application-name][content=?]", "Icon Tracker"
    assert_select ".site-title span", "Icon Tracker"
    assert_select ".site-footer p", /\AIcon Tracker is free software under the GNU AGPL, version 3 or later\./
  end

  test "page titles name the page once, then the site" do
    get new_session_path

    assert_select "title", "Sign in · Icon Tracker"
  end

  test "a custom site name appears in titles, header and footer" do
    with_site_name("Levkas") do
      with_env("SOURCE_CODE_URL" => "https://git.example.org/icon-tracker") do
        get new_session_path
      end
    end

    assert_select "title", "Sign in · Levkas"
    assert_select "meta[name=application-name][content=?]", "Levkas"
    assert_select ".site-title span", "Levkas"
    assert_select ".site-footer p", /\ALevkas runs Icon Tracker, free software under the GNU AGPL, version 3 or later\./
    assert_select ".site-footer a[href=?]", "https://git.example.org/icon-tracker", text: "Source code"
    assert_no_match(/Icon Tracker is free software/, response.body)
  end

  test "the embed title uses the site name" do
    with_site_name("Levkas") { get embed_icon_path(icons(:pokrov)) }

    assert_select "title", "Upcoming visits · #{icons(:pokrov).name} · Levkas"
  end

  test "authenticator apps are told the site name" do
    with_site_name("Levkas") do
      assert_includes User.totp_for(ROTP::Base32.random).provisioning_uri("someone@example.org"), "issuer=Levkas"
    end
  end
end
