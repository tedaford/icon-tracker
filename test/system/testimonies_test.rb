require_relative "../test_helpers/public_system_test_case"

# The public testimony form in a browser. Cloudflare Turnstile only appears
# when TURNSTILE_SITE_KEY and TURNSTILE_SECRET_KEY are set; Cloudflare is
# never contacted (its script is a local stub, its verification a lambda).
class TestimoniesTest < PublicSystemTestCase
  TURNSTILE_SCRIPT_URL = "#{TurnstileVerification::ORIGIN}/turnstile/v0/api.js?render=explicit".freeze

  # Stands in for Cloudflare's script: render() adds the token field the
  # real widget adds to the form.
  FAKE_TURNSTILE = <<~JS.freeze
    window.turnstile = {
      render(element, options) {
        const input = document.createElement("input")
        input.type = "hidden"
        input.name = "cf-turnstile-response"
        input.value = "token-for-" + options.sitekey
        element.appendChild(input)
        element.dataset.rendered = "true"
        element.dataset.language = options.language
        return "widget-1"
      },
      remove() {}
    }
  JS

  setup do
    @icon = icons(:pokrov)
  end

  test "without Turnstile the form submits through the browser and loads nothing from Cloudflare" do
    visit icon_path(@icon)
    assert_no_selector "[data-controller=turnstile]", visible: :all

    assert_difference -> { @icon.testimonies.where(status: "pending").count }, 1 do
      fill_in_testimony
      click_on "Send testimony"
      assert_text "Thank you. Your testimony was received and will appear after a moderator reviews it."
    end
    assert_current_path icon_path(@icon)
    assert_equal "Through the browser", Testimony.order(:id).last.display_name
    assert_empty external_requests.map(&:url).grep(/cloudflare/)
    assert_clean_console
  end

  test "with Turnstile configured the widget loads under the CSP and its token is checked" do
    @devtools.stub(TURNSTILE_SCRIPT_URL, body: FAKE_TURNSTILE, content_type: "text/javascript")
    checked_tokens = []
    verifier = TurnstileVerification.verifier
    TurnstileVerification.verifier = ->(token:, remote_ip:) { checked_tokens << token }

    with_env("TURNSTILE_SITE_KEY" => "test-site-key", "TURNSTILE_SECRET_KEY" => "test-secret") do
      visit icon_path(@icon)
      assert_selector "[data-controller=turnstile][data-rendered=true]", visible: :all

      fill_in_testimony
      click_on "Send testimony"
      assert_text "Thank you. Your testimony was received"
    end
    assert_equal [ "token-for-test-site-key" ], checked_tokens
    assert_includes external_requests.map(&:url), TURNSTILE_SCRIPT_URL
    assert_clean_console
  ensure
    TurnstileVerification.verifier = verifier
  end

  test "in Russian the form, the Turnstile widget and the thanks are in Russian" do
    @devtools.stub(TURNSTILE_SCRIPT_URL, body: FAKE_TURNSTILE, content_type: "text/javascript")
    verifier = TurnstileVerification.verifier
    TurnstileVerification.verifier = ->(token:, remote_ip:) { true }

    with_env("TURNSTILE_SITE_KEY" => "test-site-key", "TURNSTILE_SECRET_KEY" => "test-secret") do
      visit icon_path(@icon, locale: "ru")
      assert_selector "[data-controller=turnstile][data-rendered=true][data-language=ru]", visible: :all

      fill_in "Ваше свидетельство", with: "Мы молились перед иконой и получили утешение."
      fill_in "Имя для публикации (необязательно)", with: "Мария"
      check "Я даю согласие на публикацию этого свидетельства с указанным выше именем на этом сайте."
      click_on "Отправить свидетельство"
      assert_text "Спасибо! Ваше свидетельство получено и появится на сайте после проверки модератором."
    end
    assert_equal "Мария", Testimony.order(:id).last.display_name
    assert_clean_console
  ensure
    TurnstileVerification.verifier = verifier
  end

  test "when Turnstile cannot load, the form says so in the reader's language" do
    # A broken script that never defines window.turnstile.
    @devtools.stub(TURNSTILE_SCRIPT_URL, body: "throw new Error('Turnstile is broken')", content_type: "text/javascript")
    with_env("TURNSTILE_SITE_KEY" => "test-site-key", "TURNSTILE_SECRET_KEY" => "test-secret") do
      visit icon_path(@icon, locale: "ru")
      assert_selector "[data-controller=turnstile] [role=alert]",
        text: "Не удалось загрузить защиту от спама. Обновите страницу и попробуйте ещё раз."
    end
  end

  private

  def fill_in_testimony
    fill_in "Your testimony", with: "We prayed before the icon and were consoled."
    fill_in "Name to show (optional)", with: "Through the browser"
    check "I agree that this testimony, with the name above, may be published on this website."
  end
end
