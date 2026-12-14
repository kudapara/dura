require "application_system_test_case"

# Motion, sound and haptics (lib/sound.js, lib/motion.js, lib/interactions.js)
# in a real browser, with animations on.
class MotionSystemTest < ApplicationSystemTestCase
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    cash_in!(@household, { env(@household, "Groceries") => 10_000 })
  end

  # Import an app module through the page's import map and run code with it.
  def with_module(name, body)
    evaluate_async_script(<<~JS)
      const done = arguments[0]
      import(#{name.to_json}).then(m => done((function (m) { #{body} })(m)), e => done("error: " + e.message))
    JS
  end

  # Record what the page does: attribute and class changes, nodes added.
  def start_recording
    execute_script(<<~JS)
      window.__seen = []
      new MutationObserver(rs => rs.forEach(r => {
        if (r.type === "attributes") window.__seen.push(r.attributeName + ":" + (r.target.getAttribute(r.attributeName) ?? "-") + ":" + r.target.className)
        r.addedNodes.forEach(n => n.className && window.__seen.push("added:" + n.className))
      })).observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: [ "class", "data-busy" ] })
    JS
  end

  def recorded = evaluate_script("window.__seen")

  def record_spend(amount)
    open_envelope "Groceries"
    within("#sheet") { click_on "Spend" }
    within "#sheet" do
      fill_in "Amount", with: amount
      start_recording
      click_on "Record $#{amount}.00"
    end
    assert_envelope "Groceries", "$#{100 - amount.to_i}.00"
  end

  test "sound follows the saved preference, read live" do
    @kuda.update!(sound_enabled: false)
    sign_in_through_ui @kuda
    assert_equal "false", find("meta[name='sound-enabled']", visible: false)[:content]
    assert_equal false, with_module("lib/sound", "return m.play('tap')")
    assert_equal false, with_module("lib/haptics", "return m.haptic('tap')")

    visit settings_section_path("appearance")
    within("#appearance") { find("label[for=user_sound_enabled]").click }
    assert_equal "true", find("meta[name='sound-enabled']", visible: false)[:content]
    # Old names still work, as aliases of the new set.
    assert_equal true, with_module("lib/sound", "return m.play('chaching')")
    assert_selector "#appearance-status", text: "Saved"
    assert @kuda.reload.sound_enabled

    visit root_path
    assert_equal "true", find("meta[name='sound-enabled']", visible: false)[:content]
  end

  test "new people start with sound off" do
    assert_not User.new.sound_enabled
  end

  test "a toast is announced in the live region, offers its action and waits while hovered" do
    sign_in_through_ui @kuda
    region = find("#toasts", visible: :all)
    assert_equal "status", region[:role]
    assert_equal "polite", region["aria-live"]

    with_module("lib/fx", "m.toast('🧮 Spent $12 from Groceries', { duration: 700, action: { label: 'Undo', onClick: () => document.body.dataset.undone = '1' } }); return true")
    within "#toasts" do
      assert_selector ".toast", text: "Spent $12 from Groceries"
      assert_no_text "🧮" # no emoji as interface (BRAND.md)
      find(".toast").hover
      sleep 1.2
      assert_selector ".toast", text: "Spent $12 from Groceries" # paused while hovered
      click_on "Undo"
    end
    assert_equal "1", evaluate_script("document.body.dataset.undone")
    assert_no_selector "#toasts .toast"
  end

  test "a spend rolls the amounts, and the submit button shows it is busy" do
    sign_in_through_ui @kuda
    record_spend "12"
    seen = recorded
    assert seen.any? { it.start_with?("data-busy::") }, "the submitter was marked busy: #{seen.first(5)}"
    assert seen.any? { it.include?("m-rolling") }, "an amount rolled"
    assert_no_selector ".m-rolling", wait: 3
    assert_selector "#table_header .onhand", text: "$88.00"
  end

  test "reduced motion keeps the change and drops the movement" do
    @kuda.update!(motion: "reduced")
    sign_in_through_ui @kuda
    assert_selector "html[data-motion=reduced]", visible: :all
    assert_equal "reduced", evaluate_script("document.documentElement.dataset.motion")
    assert_equal "0", evaluate_script("getComputedStyle(document.documentElement).getPropertyValue('--move').trim()")
    record_spend "12"
    seen = recorded
    assert_not seen.any? { it.include?("m-rolling") }, "no roll under reduced motion"
    assert_not seen.any? { it.include?("added:m-dot") }, "no travelling dot under reduced motion"
    assert_selector "#table_header .onhand", text: /\$88/
  end

  test "changing the theme cross-fades through a view transition" do
    sign_in_through_ui @kuda
    visit settings_section_path("appearance")
    execute_script(<<~JS)
      window.__transitions = 0
      const start = document.startViewTransition?.bind(document)
      if (start) document.startViewTransition = (cb) => { window.__transitions++; return start(cb) }
    JS
    within("#appearance") { find(".seg label", text: "Dark").click }
    assert_selector "html[data-theme=dark]", visible: :all
    assert_equal 1, evaluate_script("window.__transitions")
  end

  test "the styleguide plays every cue and replays every animation without errors" do
    @kuda.update!(sound_enabled: true)
    sign_in_through_ui @kuda
    visit styleguide_path(anchor: "motion")
    within "#motion" do
      %w[tap open close drop spend move settle save goal nope].each { find("button[aria-label='Play #{it}']").click }
      all(".sg-mo-replay").each(&:click)
    end
    assert_selector "#toasts .toast", text: "Spent $12 from Groceries"
  end
end
