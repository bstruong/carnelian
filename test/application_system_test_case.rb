require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]

  # Chrome 158+ rejects CDP Storage.clearDataForOrigin with origin: "*"
  # (Capybara 3.40 chrome_driver#reset!), which fails teardown after green asserts.
  def after_teardown
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => error
    raise unless error.message.include?("is not a valid URL")
  end
end
