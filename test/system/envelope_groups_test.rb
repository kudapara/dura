require "application_system_test_case"

# Envelope groups in a real browser (BRIEF R5-R7): make a group on /arrange,
# put envelopes in it, see it as a section on the table in the Groups style,
# collapse it (remembered on this device), delete it and keep every envelope.
class EnvelopeGroupsSystemTest < ApplicationSystemTestCase
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    cash_in!(@household, { env(@household, "Groceries") => 5_000, env(@household, "Transport") => 2_000 })
  end

  def rows_in(scope) = all("#{scope} .arow").map { it[:"data-name"] }
  def section_names = all("details.tsec .tsec-name").map(&:text)
  def arrow(label) = find("button[aria-label=#{label.to_json}]")

  def make_group(name)
    fill_in "New group name", with: name
    click_on "New group"
    assert_selector ".agroup[data-name=#{name.to_json}]"
  end

  test "make a group, fill it, see it on the Groups table, collapse it, delete it" do
    sign_in_through_ui @kuda
    click_on "Arrange"
    find("label.style-opt", text: "Groups").click
    assert_selector "#table-style [role=status]", text: "Saved. Your table is Groups."

    make_group "Bills"
    bills = @household.envelope_groups.find_by!(name: "Bills")
    assert_selector ".arrange-page.has-groups"
    # Groceries and Transport are the first two under Other: "up" lifts each into Bills.
    arrow("Move Groceries up").click
    arrow("Move Transport up").click
    assert_equal %w[Groceries Transport], rows_in("#arrange-group-#{bills.id}")
    assert_equal [ "Gas", "Airtime & data" ], rows_in(".aother")
    assert_selector "[aria-live=polite]", text: "Transport, in Bills, 2 of 2", visible: :all

    click_on "Done"
    assert_current_path root_path
    assert_text "Saved the order and the groups."
    assert_selector "section.tbl[data-table-style=groups]"
    assert_equal %w[Bills Other], section_names
    within("#section_envelope_group_#{bills.id}") do
      assert_selector ".tsec-meta", text: "2 envelopes · $70.00 inside"
      assert_envelope "Groceries", "$50.00"
      assert_envelope "Transport", "$20.00"
    end
    assert_equal 0, evaluate_script("Array.from(document.querySelectorAll('section.tbl .slot')).filter(e => getComputedStyle(e).transform !== 'none' && getComputedStyle(e).transform !== 'matrix(1, 0, 0, 1, 0, 0)').length")

    # Collapse Bills: remembered on this device across a reload.
    find("#section_envelope_group_#{bills.id} summary").click
    assert_no_selector "#section_envelope_group_#{bills.id} .slot", visible: true
    visit root_path
    assert_selector "#section_envelope_group_#{bills.id}:not([open])"
    assert_selector "#envelope_group_other_section[open]"

    # Delete the group: its envelopes stay, now under Other.
    click_on "Arrange"
    accept_confirm_dialog(/Envelopes in it move to Other/) do
      find("button[aria-label='Delete the Bills group']").click
    end
    assert_no_selector ".agroup[data-group-id='#{bills.id}']"
    assert_equal [ "Gas", "Airtime & data", "Groceries", "Transport" ], rows_in(".aother")
    assert_not EnvelopeGroup.exists?(bills.id)

    visit root_path
    assert_selector ".tgroups-empty", text: "No groups yet"
    assert_envelope "Groceries", "$50.00"
    assert_envelope "Transport", "$20.00"
    assert_equal 4, all("section.tbl .slot").size
  end

  test "drag an envelope into an empty group, rename the group inline" do
    @household.envelope_groups.create!(name: "Fun")
    sign_in_through_ui @kuda
    visit arrangement_path
    fun = @household.envelope_groups.first
    drag("#arrange-#{env(@household, "Airtime & data").id} .grip", "#arrange-group-#{fun.id} .arrange-list")
    assert_equal [ "Airtime & data" ], rows_in("#arrange-group-#{fun.id}")

    field = find("#group-#{fun.id}-name")
    field.fill_in with: "Fun money"
    field.send_keys(:tab) # change -> saves the name at once
    assert_selector "button[aria-label='Delete the Fun money group']"
    assert_equal "Fun money", fun.reload.name
    # The unsaved move survived the rename.
    assert_equal [ "Airtime & data" ], rows_in("#arrange-group-#{fun.id}")

    click_on "Done"
    assert_text "Saved the order and the groups."
    assert_equal fun.id, env(@household, "Airtime & data").reload.envelope_group_id
  end

  test "the back link asks before dropping unsaved changes, but not after Done" do
    sign_in_through_ui @kuda
    visit arrangement_path
    find("a.back", text: "Table").click # nothing changed: no question
    assert_current_path root_path

    visit arrangement_path
    arrow("Move Gas up").click
    dismiss_confirm_dialog("Leave without saving?") { find("a.back", text: "Table").click }
    assert_current_path arrangement_path
    accept_confirm_dialog("Leave without saving?") { find("a.back", text: "Table").click }
    assert_current_path root_path
    assert_equal "Groceries", @household.envelopes.spendable.ordered.first.name
  end

  test "while dragging, the gap is a full-height dashed outline and only the lifted copy floats" do
    sign_in_through_ui @kuda
    visit arrangement_path
    from = "#arrange-#{env(@household, "Gas").id}"
    execute_script("document.querySelector(#{"#{from} .grip".to_json}).scrollIntoView({block: 'center'})")
    height = evaluate_script("document.querySelector(#{from.to_json}).getBoundingClientRect().height")
    a = center("#{from} .grip")
    mouse = page.driver.browser.mouse
    mouse.move(x: a[0], y: a[1])
    mouse.down
    mouse.move(x: a[0], y: a[1] - 40, steps: 6)
    state = evaluate_script(<<~JS)
      (() => {
        const gap = document.querySelector('.arow.is-ghost'), lifted = document.querySelector('.is-dragging')
        const others = Array.from(document.querySelectorAll('.arow:not(.is-ghost):not(.is-dragging)'))
        return { gapHeight: gap.getBoundingClientRect().height, outline: getComputedStyle(gap).outlineStyle,
                 lifted: !!lifted && getComputedStyle(lifted).opacity, others: others.map(r => getComputedStyle(r).opacity) }
      })()
    JS
    mouse.up
    assert_in_delta height, state["gapHeight"], 1
    assert_equal "dashed", state["outline"]
    assert_equal "1", state["lifted"]
    assert_equal [ "1" ], state["others"].uniq
  end

  test "the last row scrolls clear of the sticky Done bar" do
    10.times { |i| @household.envelopes.create!(name: "Extra #{i}", color: Envelope::COLORS[i % Envelope::COLORS.size]) }
    sign_in_through_ui @kuda
    visit arrangement_path
    execute_script("window.scrollTo(0, document.body.scrollHeight)")
    gap = evaluate_script(<<~JS)
      (() => {
        const rows = document.querySelectorAll('.arow')
        const last = rows[rows.length - 1].getBoundingClientRect()
        const bar = document.querySelector('.arrange-done .btn').getBoundingClientRect()
        return bar.top - last.bottom
      })()
    JS
    assert_operator gap, :>=, 0
  end

  # Sortable runs in fallback (pointer) mode, so drive the real mouse in steps.
  def drag(from, to)
    mouse = page.driver.browser.mouse
    execute_script("document.querySelector(#{from.to_json}).scrollIntoView({block: 'center'})")
    a = center(from)
    b = center(to)
    mouse.move(x: a[0], y: a[1])
    mouse.down
    mouse.move(x: a[0], y: a[1] - 6, steps: 3)
    mouse.move(x: b[0], y: b[1], steps: 14)
    mouse.up
  end

  def center(selector)
    evaluate_script("(r => [r.x + r.width / 2, r.y + r.height / 2])(document.querySelector(#{selector.to_json}).getBoundingClientRect())")
  end
end
