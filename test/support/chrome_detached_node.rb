# frozen_string_literal: true

require 'selenium/webdriver'

# Chrome 158 reports a node that detached while Capybara was polling as an
# UnknownError ("Node with given id does not belong to the document") rather than
# a StaleElementReferenceError. Capybara matches retryable errors by class, so it
# does not recognise this one and any assertion that polls across a navigation
# errors instead of waiting - sign_in_user's redirect, or a live WebSocket update
# replacing a list node. StaleElementReferenceError is in Capybara's
# invalid_element_errors, so translating it lets Capybara#synchronize retry until
# the node is really gone.
# ponytail: drop once chromedriver reports this as a stale element reference
module ChromeDetachedNode
  DETACHED_NODE = 'does not belong to the document'

  private

  def execute(...)
    super
  rescue Selenium::WebDriver::Error::UnknownError => e
    raise unless e.message.to_s.include?(DETACHED_NODE)

    raise Selenium::WebDriver::Error::StaleElementReferenceError, e.message
  end
end

Selenium::WebDriver::Remote::Bridge.prepend ChromeDetachedNode
