require "application_system_test_case"

# The share card is drawn in the browser, so the proof that it is a real PNG
# has to be a browser test: render both shapes and read the data URL back.
class RecapTest < ApplicationSystemTestCase
  setup do
    travel_to Time.zone.local(2026, 12, 11, 12)
    @household = create_household(name: "Moyo family")
    @user = owner_of(@household)
    cash_in!(@household, { env(@household, "Groceries") => 30_000, @household.piggy => 5_000 }, electronic: 37_000)
    spend!(@household, env(@household, "Groceries"), 6_000)
  end

  teardown { travel_back }

  test "the recap page draws a story and a square PNG" do
    sign_in_through_ui(@user)
    visit recap_path

    assert_selector "h1", text: /December 2026 recap/
    assert_selector "canvas.recap-canvas"
    assert_selector "[data-recap-ready]"

    story = page.evaluate_script("window.DuraRecap.render('story')")
    assert story.start_with?("data:image/png;base64,"), "story card is not a PNG: #{story[0, 40]}"
    assert story.length > 2_000, "story card looks empty"

    square = page.evaluate_script("window.DuraRecap.render('square')")
    assert square.start_with?("data:image/png;base64,"), "square card is not a PNG"
    assert square.length > 2_000, "square card looks empty"

    page.evaluate_script("document.querySelector('input[name=recap-size][value=square]').click()")
    assert_equal 1080, page.evaluate_script("document.querySelector('canvas.recap-canvas').width")
    assert_equal 1080, page.evaluate_script("document.querySelector('canvas.recap-canvas').height")
  end
end
