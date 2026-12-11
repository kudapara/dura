require "application_system_test_case"

# Long entry text stays readable on a phone: the row's title opens in place
# with a real button (aria-expanded), by tap and by keyboard, and closes again.
class EntryRowsSystemTest < ApplicationSystemTestCase
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
  end

  test "a long spend note opens in full at phone width" do
    note = "Paint and brushes for the back room, plus a new roller and tape for the edges. " * 3
    note = note[0, 200]
    cash_in!(@household, { @groceries => 5_000 })
    spend!(@household, @groceries, 1_000, note: note)

    sign_in_through_ui @kuda
    visit entries_path

    row = find(".list li", text: note[0, 30])
    button = row.find("button.xp")
    assert_equal "false", button["aria-expanded"]
    assert clipped?(row, ".t"), "the title should be cut off before opening"

    button.click
    assert_equal "true", button["aria-expanded"]
    assert_not clipped?(row, ".t"), "the whole title should fit after opening"
    assert_not clipped?(row, ".d"), "the sub-line should wrap after opening"

    # Keyboard: focus the real button and press Enter through the browser.
    # (Element#send_keys clicks the node first, which would toggle it twice.)
    execute_script("document.querySelector(#{("##{row[:id]} button.xp").to_json}).focus()")
    page.driver.browser.keyboard.type(:Enter)
    assert_equal "false", button["aria-expanded"]
    assert clipped?(row, ".t")
  end

  private
    # Is the text wider than its box, i.e. hidden by the ellipsis?
    def clipped?(row, selector)
      evaluate_script(<<~JS)
        (() => {
          const el = document.querySelector(#{("##{row[:id]} #{selector}").to_json})
          return el.scrollWidth > el.clientWidth + 1
        })()
      JS
    end
end
