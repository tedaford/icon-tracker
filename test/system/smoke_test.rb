require "application_system_test_case"

class SmokeTest < ApplicationSystemTestCase
  test "the home page loads in a browser without console errors" do
    visit root_path
    assert_selector "h1"
    assert_empty browser_console_errors
  end
end
