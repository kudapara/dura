require "test_helper"

# The app's navigation model (NavigationHelper): every feature has a home in
# the tab bar, the rail and the Plan and Money hubs; the current page is
# marked; back links name where they go; bare pages stay bare.
class NavigationTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "sheet" }.freeze

  setup do
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @bill = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: @household.today + 3,
      repeat: "monthly", envelope: @groceries, created_by: @kuda)
    sign_in_with_household(@kuda, @household)
  end

  test "the tab bar has four labelled destinations and Record spend in the middle" do
    get root_path
    assert_select "nav.tabbar[aria-label=Main] a.tab", 5
    %w[Table Plan Spend Money You].each { |label| assert_select "nav.tabbar a.tab span", text: label }
    assert_select "nav.tabbar a#nav-spend[href=?][data-turbo-frame=sheet]", new_spend_path
    assert_select "nav.tabbar a#tab-table[aria-current=page]"
  end

  test "every destination in the rail and the hubs is reachable" do
    get root_path
    links = css_select(".rail a.rail-link").map { |a| a["href"] }
    assert_includes links, bills_path
    assert_includes links, loans_path
    assert_includes links, debt_plan_path
    assert_includes links, mukando_root_path
    get plan_path
    links += css_select(".hub-row").map { |a| a["href"] }
    get money_path
    links += css_select(".hub-row").map { |a| a["href"] }
    assert_includes links, expected_incomes_path
    assert_includes links, count_everything_path
    links.uniq.each do |path|
      get path, headers: (path == piggy_path ? FRAME : {})
      assert_response :success, "#{path} is not reachable"
    end
  end

  test "the hubs show labelled rows, not bare icons" do
    get plan_path
    assert_select "h1", "Plan"
    assert_select "#hub-bills .hub-t", text: /Bills/
    assert_select "#hub-bills .hub-d", text: /1 bill to pay/
    assert_select "#hub-debt .hub-t", text: "Paying off debt"
    get money_path
    assert_select "h1", "Money"
    assert_select "#hub-activity .hub-t", text: "Activity"
    assert_select "#hub-loans .hub-t", text: "Loans"
    assert_select "#hub-savings[data-turbo-frame=sheet]"
  end

  test "the current page and its section are marked" do
    get plan_path
    assert_select "a#tab-plan[aria-current=page]"
    assert_select ".rail a.rail-top[href=?][aria-current=page]", plan_path

    get bills_path
    assert_select "a#tab-plan[aria-current=true]"
    assert_select "a#rail-bills[aria-current=page]"
    assert_select "a#tab-table[aria-current]", false

    get bill_path(@bill)
    assert_select "a#rail-bills[aria-current=true]"

    get entries_path
    assert_select "a#tab-money[aria-current=true]"
    assert_select "a#rail-activity[aria-current=page]"

    get settings_path
    assert_select "a#tab-you[aria-current=page]"
  end

  test "back links say where they go" do
    { bills_path => "Plan", bill_path(@bill) => "Bills", entries_path => "Money", loans_path => "Money",
      month_summary_path => "Money", recap_path => "Month summary", coach_path => "Plan",
      funding_sources_path => "Money", memberships_path => "Household", stamps_path => "Money",
      new_envelope_spend_path(@groceries) => "Table" }.each do |path, label|
      get path
      assert_response :success
      assert_select "a.back", { text: label }, "#{path} should go back to #{label}"
    end
    list = @household.grocery_lists.create!(name: "Month-end", envelope: @groceries, created_by: @kuda)
    get grocery_list_path(list)
    assert_select "a.back[href=?]", grocery_lists_path, text: "Shopping lists"
  end

  test "hubs have no back link: the tab bar is the way out" do
    [ plan_path, money_path, settings_path ].each do |path|
      get path
      assert_select "a.back", false, "#{path} has a back link"
    end
  end

  test "the household menu lists tables with the current one checked, then New and Join" do
    other = create_household(user: @kuda, name: "Gogo's house")
    get root_path
    assert_select "button.hh-trigger[popovertarget=household-menu]", minimum: 1
    assert_select "#household-menu[role=menu]" do
      assert_select "[role=menuitemradio][aria-checked=true]", text: /Moyo family/
      assert_select "form[action=?] [role=menuitemradio][aria-checked=false]", switch_household_path(other), text: /Gogo's house/
      assert_select "a#new-household[href=?]", new_household_path
      assert_select "a#join-household[href=?]", new_join_path
    end
    assert_select "select#household-switch", false
  end

  test "the person's menu holds settings, appearance, stamps, sound, install, shortcuts, help and sign out" do
    get root_path
    assert_select "#app-menu[role=menu]" do
      assert_select "a#settings-entry[href=?]", settings_path
      assert_select "a#appearance-entry[href=?]", settings_section_path("appearance")
      assert_select "a#stamps-entry[href=?]", stamps_path
      assert_select "[data-action='sound#toggle'][role=menuitemcheckbox]"
      assert_select "#install-entry"
      assert_select "#shortcuts-entry"
      assert_select "a#help-entry[href=?]", guides_path
      assert_select "form[action=?] #sign-out", session_path
    end
  end

  test "the palette and shortcuts dialog are on every shell page, with the envelopes" do
    get bills_path
    assert_select "dialog#palette input[role=combobox][aria-controls=palette-list]"
    assert_select "#palette-list [role=option][data-url=?]", envelope_path(@groceries)
    assert_select "#palette-list [role=option][data-url=?][data-sheet='1']", new_spend_path
    assert_select "dialog#shortcuts kbd", text: "?"
  end

  test "page transitions are on unless the person reduced motion" do
    get root_path
    assert_select "meta[name=view-transition][content=same-origin]"
    @kuda.update!(motion: "reduced")
    get root_path
    assert_select "meta[name=view-transition]", false
  end

  test "confirmations open as a centred dialog; forms as a drawer" do
    get new_settlement_path(debtor_id: @groceries.id, creditor_id: env(@household, "Transport").id), headers: FRAME
    assert_select ".sheet-head[data-sheet-variant=dialog]"
    get new_envelope_spend_path(@groceries), headers: FRAME
    assert_select ".sheet-head[data-sheet-variant]", false
  end

  test "signed-out pages and the consent gate have no shell" do
    delete session_path
    get new_session_path
    assert_select ".rail, .tabbar, .topbar", false

    user = create_user("Tino", consent: false)
    sign_in_as(user)
    get consent_path
    assert_select ".rail, .tabbar, .topbar", false
  end

  test "mukando without a household: a top bar and the menu, no tab bar" do
    loner = create_user("Chipo")
    sign_in_as(loner)
    get mukando_root_path
    assert_response :success
    assert_select ".topbar"
    assert_select "#app-menu"
    assert_select ".tabbar", false
    assert_select "dialog#sheet-dialog"
  end
end
