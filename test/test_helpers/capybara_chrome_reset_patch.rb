# Capybara 3.40.0 resets Chrome with Storage.clearDataForOrigin(origin: "*"),
# which Chrome 158+ rejects ("* is not a valid URL"), so every browser test
# errors in teardown. Backport of the upstream fix (teamcapybara/capybara
# PR 2868, merged after 3.40.0): fall back to clearing all cookies. The app
# keeps nothing in localStorage. Delete this file once a Capybara release
# includes the fix.
if Gem.loaded_specs.fetch("capybara").version == Gem::Version.new("3.40.0")
  require "capybara/selenium/driver"
  require "capybara/selenium/driver_specializations/chrome_driver"

  Capybara::Selenium::Driver::ChromeDriver.prepend(Module.new do
    def execute_cdp(command, **params)
      super
    rescue Selenium::WebDriver::Error::InvalidArgumentError
      raise unless command == "Storage.clearDataForOrigin" && params[:origin] == "*"

      super("Network.clearBrowserCookies")
    end
  end)
end
