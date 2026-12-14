require "application_system_test_case"

# Table styles in a real browser: the picker saves in place, List really is
# straight (computed transforms, not just an attribute) and a List row opens
# the same sheet as a card.
class TableStylesSystemTest < ApplicationSystemTestCase
  IDENTITY = [ "none", "matrix(1, 0, 0, 1, 0, 0)" ].freeze

  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    cash_in!(@household, { env(@household, "Groceries") => 5_000, env(@household, "Transport") => 2_000 })
  end

  def transform_of(selector)
    evaluate_script("Array.from(document.querySelectorAll(#{selector.to_json})).map(e => getComputedStyle(e).transform)")
  end

  test "pick a style in Settings, then the table follows it" do
    sign_in_through_ui @kuda
    assert_selector "section.tbl[data-table-style=grid]"
    # The rebrand dropped the tilt: every style draws straight cards.
    assert_empty transform_of("section.tbl .slot").reject { IDENTITY.include?(it) }, "cards are never tilted"

    visit settings_section_path("appearance")
    within "#table-style" do
      find("label.style-opt", text: "List").click
      assert_selector "[role=status]", text: "Saved. Your table is List."
    end
    assert_current_path settings_section_path("appearance")
    assert_equal "list", @kuda.reload.table_style

    find("#tab-table").click
    assert_selector "section.tbl[data-table-style=list]"
    assert_empty transform_of("section.tbl .slot").reject { IDENTITY.include?(it) }, "list rows must be straight"
    assert_envelope "Groceries", "$50.00"
  end

  test "a list row is one big tap target that opens the envelope sheet" do
    @kuda.update!(table_style: "list")
    sign_in_through_ui @kuda
    assert_selector "section.tbl[data-table-style=list]"
    row = find(".slot", text: "Groceries")
    assert_text "$50.00"
    height = evaluate_script("document.getElementById(#{row[:id].to_json}).getBoundingClientRect().height")
    assert_operator height, :>=, 44
    row.click
    assert_selector "#sheet .env-acts"
    within("#sheet") { assert_text "Groceries" }
  end
end
