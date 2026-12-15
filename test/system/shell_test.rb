require "application_system_test_case"

# The app shell in a real browser: the tab bar and hubs on a phone, the sheet
# (focus, Escape, drag to close), and on a desktop the rail, the drawer, the
# keyboard shortcuts and the quick-jump palette.
class ShellTest < ApplicationSystemTestCase
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 50_000 })
  end

  def desktop! = page.current_window.resize_to(1280, 900)

  def press(key) = find("body").send_keys(key)

  def sheet_open? = evaluate_script("document.getElementById('sheet-dialog').open")

  test "phone: the tabs and hubs reach every feature, and back links name the parent" do
    sign_in_through_ui @rudo
    assert_selector "#tab-table[aria-current=page]"
    find("#tab-plan").click
    assert_selector "h1", text: "Plan"
    assert_selector "#tab-plan[aria-current=page]"
    find("#hub-bills").click
    assert_selector "h1", text: "Bills"
    assert_selector "#tab-plan[aria-current=true]"
    find("a.back", text: "Plan").click
    assert_selector "h1", text: "Plan"
    find("#tab-money").click
    find("#hub-activity").click
    assert_selector "a.back", text: "Money"
    find("#tab-you").click
    assert_selector "h1", text: "Settings"
  end

  test "phone: Spend opens the sheet; Escape closes it and focus goes back to the tab" do
    sign_in_through_ui @rudo
    find("#nav-spend").click
    within("#sheet") { assert_selector "#sheet-title", text: "Record a spend" }
    find("#sheet-dialog").send_keys(:escape)
    assert_no_selector "#sheet-dialog[open]"
    assert_equal "nav-spend", evaluate_script("document.activeElement.id")
  end

  test "phone: dragging the handle down closes the sheet; a small drag springs back" do
    sign_in_through_ui @rudo
    find("#nav-spend").click
    within("#sheet") { assert_selector "#sheet-title", text: "Record a spend" }
    sleep 0.4 # let the sheet finish arriving
    x, y = evaluate_script("(() => { const r = document.querySelector('#sheet .grab').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] })()")
    mouse = page.driver.browser.mouse
    mouse.move(x: x, y: y).down
    mouse.move(x: x, y: y + 20, steps: 4) # under the 24 px flick threshold
    mouse.up
    sleep 0.4
    assert sheet_open?, "a short drag keeps the sheet open"
    mouse.move(x: x, y: y).down
    mouse.move(x: x, y: y + 500, steps: 8)
    mouse.up
    assert_no_selector "#sheet-dialog[open]"
  end

  test "desktop: the rail, the drawer, shortcuts and the palette" do
    desktop!
    sign_in_through_ui @rudo
    assert_selector ".rail nav[aria-label=Main]"
    assert_no_selector ".tabbar", visible: true

    # S records a spend, in a right-hand drawer.
    press "s"
    within("#sheet") { assert_selector "#sheet-title", text: "Record a spend" }
    sleep 0.4 # let the drawer finish arriving
    right, width = evaluate_script("(() => { const d = document.getElementById('sheet-dialog'); return [innerWidth - d.offsetLeft - d.offsetWidth, d.offsetWidth] })()")
    assert_operator right, :<=, 12, "the drawer sits at the right edge"
    assert_operator width, :<=, 480
    find("#sheet-dialog").send_keys(:escape)
    assert_no_selector "#sheet-dialog[open]"

    # G then P goes to Plan.
    press "g"
    press "p"
    assert_selector "h1", text: "Plan"
    assert_selector ".rail a.rail-top[aria-current=page]", text: "Plan"

    # ? lists the shortcuts.
    press "?"
    assert_selector "dialog#shortcuts[open]", text: "Keyboard shortcuts"
    find("dialog#shortcuts").send_keys(:escape)
    assert_no_selector "dialog#shortcuts[open]"

    # / opens the palette; typing filters; Enter goes.
    press "/"
    assert_selector "dialog#palette[open]"
    find("#palette-input").send_keys("shopping")
    assert_selector "#palette-list [role=option][aria-selected=true]", text: "Shopping lists"
    assert_no_selector "#palette-list [role=option]", text: "Bills"
    find("#palette-input").send_keys(:enter)
    assert_selector "h1", text: "Shopping lists"

    # Ctrl+K opens it too, and an envelope opens in the sheet.
    find("body").send_keys([ :control, "k" ])
    assert_selector "dialog#palette[open]"
    find("#palette-input").send_keys("groceries", :enter)
    within("#sheet") { assert_selector "#sheet-title", text: "Groceries" }
  end

  test "shortcuts wait while you type in a field" do
    desktop!
    sign_in_through_ui @rudo
    press "/"
    find("#palette-input").send_keys("s")
    assert_selector "dialog#palette[open]"
    assert_not sheet_open?, "typing s in the palette is a search, not a spend"
  end

  test "the person's menu opens the shortcuts list and the household menu lists the tables" do
    sign_in_through_ui @rudo
    open_menu_item("#shortcuts-entry")
    assert_selector "dialog#shortcuts[open]"
    find("dialog#shortcuts").send_keys(:escape)
    find(".topbar .hh-trigger").click
    assert_selector "#household-menu [role=menuitemradio][aria-checked=true]", text: "Moyo family"
    assert_selector "#household-menu a", text: "New household"
  end
end
