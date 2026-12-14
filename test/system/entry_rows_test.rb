require "application_system_test_case"

# Long entry text stays tidy on a phone: the row holds two lines of title,
# and the whole row is one link to the entry page, where the full text lives.
class EntryRowsSystemTest < ApplicationSystemTestCase
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
  end

  test "a long spend note is clamped in the list and whole on the entry page" do
    note = ("Paint and brushes for the back room, plus a new roller and tape for the edges. " * 3)[0, 200].strip
    cash_in!(@household, { @groceries => 5_000 })
    spend!(@household, @groceries, 1_000, note: note)

    sign_in_through_ui @kuda
    page.current_window.resize_to(390, 844)
    visit entries_path

    row = find("#activity_entries a.erow", text: note[0, 30])
    assert clamped?(row), "the title should stop at two lines in the list"

    # The row is a real link: reachable by keyboard, opened with Enter.
    execute_script("document.querySelector('#activity_entries a.erow').focus()")
    page.driver.browser.keyboard.type(:Enter)
    within "#sheet" do
      assert_selector ".entry-amt", text: "#{Money::MINUS}$10.00"
      assert_text note
      assert_selector ".entry-acts a", text: "Edit"
    end
  end

  private
    def clamped?(row)
      evaluate_script(<<~JS)
        (() => {
          const el = document.querySelector('#activity_entries a.erow .t')
          return el.scrollHeight > el.clientHeight + 1
        })()
      JS
    end
end
