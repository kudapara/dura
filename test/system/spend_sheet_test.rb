require "application_system_test_case"

# The spend sheet in a real browser: the amount groups as you type, the
# button names the amount, an overdraw is called out first, and the toast
# after saving undoes it.
class SpendSheetSystemTest < ApplicationSystemTestCase
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    cash_in!(@household, { env(@household, "Groceries") => 5_000, env(@household, "Transport") => 2_000 })
  end

  test "record a spend from the table without picking an envelope first, then undo it" do
    sign_in_through_ui @kuda
    click_on "Record spend"
    within "#sheet" do
      assert_selector "h2", text: "Record a spend"
      find("label.env-opt", text: "Transport").click
      find("#spend_amount").send_keys("1240.5")
      assert_equal "1,240.5", find("#spend_amount").value
      assert_selector ".spend-warn", text: "Transport only holds $20.00"
      assert_button "Record $1,240.50 anyway"
      # Element#send_keys clicks first, which drops the caret mid-figure;
      # put it at the end and type through the browser's keyboard.
      execute_script("const i = document.getElementById('spend_amount'); i.focus(); i.setSelectionRange(i.value.length, i.value.length)")
      5.times { page.driver.browser.keyboard.type(:backspace) }
      assert_equal "1", find("#spend_amount").value
      assert_no_selector ".spend-warn"
      assert_text "Leaves $19.00 in Transport"
      click_on "Record $1.00"
    end
    assert_no_selector "#sheet h2"
    assert_envelope "Transport", "$19.00"
    within("#toasts .toast", text: "Recorded") do
      assert_text "Recorded $1.00 from Transport"
      click_on "Undo"
    end
    assert_envelope "Transport", "$20.00"
  end

  test "pressing record with no amount says what is missing" do
    sign_in_through_ui @kuda
    click_on "Record spend"
    within "#sheet" do
      click_on "Record spend"
      assert_selector "#spend_amount_error", text: "Enter how much you paid."
      assert_equal "true", find("#spend_amount")["aria-invalid"]
    end
  end

  test "a toast that arrives while a sheet is open shows inside it and can be tapped" do
    sign_in_through_ui @kuda
    click_on "Record spend"
    assert_selector "#sheet-dialog[open] h2", text: "Record a spend"
    execute_script(<<~JS)
      import("lib/fx").then(m => m.toast("Stamp earned", { duration: 60000, action: { label: "See", onClick: () => document.body.dataset.seen = "1" } }))
    JS
    assert_selector "#sheet-dialog #toasts .toast", text: "Stamp earned"
    within("#toasts .toast", text: "Stamp earned") { click_on "See" }
    assert_selector "body[data-seen='1']"
    find("#sheet-dialog .sheet-head button[aria-label], #sheet-dialog [data-action*='close']", match: :first).click
    assert_no_selector "#sheet-dialog[open]"
    assert_selector "body > #toasts", visible: :all
  end
end
