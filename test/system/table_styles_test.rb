require "application_system_test_case"

# Table styles in a real browser: the picker saves in place, Neat really is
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
    assert_selector "section.tbl[data-table-style=scattered]"
    assert transform_of("section.tbl .slot").any? { !IDENTITY.include?(it) }, "scattered cards should be tilted"

    visit settings_path
    within "#table-style" do
      assert_text "Just for you"
      find("label.style-opt", text: "Neat").click
      assert_selector "[role=status]", text: "Saved. Your table is Neat."
    end
    assert_current_path settings_path
    assert_equal "neat", @kuda.reload.table_style

    click_on "Back to the table"
    assert_selector "section.tbl[data-table-style=neat]"
    assert_empty transform_of("section.tbl .slot").reject { IDENTITY.include?(it) }, "neat cards must be straight"
    assert_empty transform_of("section.tbl .tag").reject { IDENTITY.include?(it) }, "neat tags must be straight"
    assert_envelope "Groceries", "$50"
  end

  test "a list row is one big tap target that opens the envelope sheet" do
    @kuda.update!(table_style: "list")
    sign_in_through_ui @kuda
    assert_selector "section.tbl[data-table-style=list]"
    assert_no_selector "section.tbl .env", visible: true
    row = find(".slot", text: "Groceries")
    assert_text "$50"
    height = evaluate_script("document.getElementById(#{row[:id].to_json}).getBoundingClientRect().height")
    assert_operator height, :>=, 44
    row.click
    assert_selector "#sheet .acts"
    within("#sheet") { assert_text "Groceries" }
  end
end
