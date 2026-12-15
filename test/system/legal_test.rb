require "application_system_test_case"

# /terms and /privacy: the "On this page" box is collapsed on phones (it would
# fill the first screen) and open on wider screens.
class LegalTest < ApplicationSystemTestCase
  test "contents box is collapsed on a phone and open on a wide screen" do
    visit terms_path
    assert_selector "#legal-toc:not([open])"
    assert_no_link "1. What Dura is"
    find("#toc-title").click
    assert_link "1. What Dura is"

    page.current_window.resize_to(1280, 800)
    visit privacy_path
    assert_selector "#legal-toc[open]"
  ensure
    page.current_window.resize_to(400, 860)
  end
end
