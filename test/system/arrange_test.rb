require "application_system_test_case"

# The Arrange page in a real browser (BRIEF R9): open it from the table header,
# move envelopes with the up/down arrows (the keyboard and screen-reader way)
# and by dragging the handle, tap Done, and the table shows the new order.
class ArrangeSystemTest < ApplicationSystemTestCase
  EXTRA = %w[Rent School Pharmacy Church Savings Clothes Gifts Petrol Internet Water].freeze

  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    EXTRA.each_with_index { |name, i| @household.envelopes.create!(name: name, color: Envelope::COLORS[i % Envelope::COLORS.size]) }
  end

  def table_order = all("section.tbl .slot").map { it[:"aria-label"][/\AOpen (.+) envelope,/, 1] }
  def arrange_order = all(".arow").map { it[:"data-name"] }
  def arrow(label) = find("button[aria-label=#{label.to_json}]")

  # Sortable runs in fallback (pointer) mode, so drive the real mouse in steps.
  def drag(from, to)
    mouse = page.driver.browser.mouse
    # Clear of the sticky Done bar, like a person would scroll first.
    execute_script("document.querySelector(#{from.to_json}).scrollIntoView({block: 'center'})")
    a = center(from)
    b = center(to)
    mouse.move(x: a[0], y: a[1])
    mouse.down
    mouse.move(x: a[0], y: a[1] - 6, steps: 3)
    mouse.move(x: b[0], y: b[1] - 8, steps: 12)
    mouse.up
  end

  def center(selector)
    evaluate_script("(r => [r.x + r.width / 2, r.y + r.height / 2])(document.querySelector(#{selector.to_json}).getBoundingClientRect())")
  end

  test "arrows move one step, Done saves and the table follows" do
    sign_in_through_ui @kuda
    assert_equal 14, table_order.size
    click_on "Arrange"
    assert_current_path arrangement_path
    assert_selector ".arow", count: 14
    assert arrow("Move Groceries up").disabled?

    arrow("Move Gas up").click
    arrow("Move Gas up").click
    assert_equal %w[Gas Groceries Transport], arrange_order.first(3)
    # Focus stays on the arrow; at the top it moves to the twin, never lost.
    assert_equal "Move Gas down", evaluate_script("document.activeElement.getAttribute('aria-label')")
    assert arrow("Move Gas up").disabled?
    assert_selector "[aria-live=polite]", text: "Gas, 1 of 14", visible: :all
    arrow("Move Water up").click
    assert_equal "Water", arrange_order[12]
    assert_equal "Groceries", @household.envelopes.spendable.ordered.first.name # nothing saved yet

    click_on "Done"
    assert_current_path root_path
    assert_text "Saved the order."
    expected = %w[Gas Groceries Transport] + [ "Airtime & data" ] + EXTRA[0..7] + %w[Water Internet]
    assert_equal expected, table_order
  end

  test "drag a row by its handle" do
    sign_in_through_ui @kuda
    visit arrangement_path
    drag("#arrange-#{env(@household, "Airtime & data").id} .grip", "#arrange-#{env(@household, "Groceries").id}")
    assert_equal "Airtime & data", arrange_order.first
    click_on "Done"
    assert_text "Saved the order."
    assert_equal "Airtime & data", table_order.first
  end
end
