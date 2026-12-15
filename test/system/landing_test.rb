require "application_system_test_case"

# The signed-out home page: one primary action, the product drawn in HTML, and
# nothing that scrolls sideways on the narrowest phone or at 200% zoom.
class LandingTest < ApplicationSystemTestCase
  def horizontal_overflow = page.evaluate_script("document.documentElement.scrollWidth - window.innerWidth")

  test "renders its primary action and has no sideways scroll at 320 px" do
    page.current_window.resize_to(320, 640)
    visit root_path
    assert_selector "h1", text: "Know what's left, together."
    assert_link "Start your household", href: new_registration_path
    assert_selector "#hero-ui .ui-hero", visible: true
    assert_equal 0, horizontal_overflow
    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    assert_selector "#close-title", text: "Start your household tonight."
    assert_equal 0, horizontal_overflow
  ensure
    page.current_window.resize_to(400, 860)
  end

  test "no sideways scroll at 640 px, a 1280 px screen at 200% zoom" do
    page.current_window.resize_to(640, 800)
    visit root_path
    assert_equal 0, horizontal_overflow
  ensure
    page.current_window.resize_to(400, 860)
  end

  test "the hero spend lands and settles on the real numbers" do
    visit root_path
    assert_selector "#hero-ui[data-state=after]", wait: 10
    assert_selector "#hero-ui .ui-hero", text: "$1,284.50"
    assert_selector "#hero-ui [data-hit] .ui-env-amt", text: "$89.50"
  end

  test "loads none of the app's JavaScript modules" do
    visit root_path
    assert_no_selector "link[rel=modulepreload]", visible: false
    assert_no_selector "script[type=importmap]", visible: false
  end
end
