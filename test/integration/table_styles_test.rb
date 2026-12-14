require "test_helper"

# Table styles (BRIEF R1-R4): a per-user display preference applied on the
# table container, never inside the card that Ledger::Broadcaster renders once
# for every member.
class TableStylesTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Mutasa home")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
    cash_in!(@household, { env(@household, "Groceries") => 5_000 })
  end

  def table_style_on_table
    get root_path
    assert_response :success
    css_select("section.tbl").first["data-table-style"]
  end

  test "scattered is the default, so existing users see no change" do
    assert_equal "scattered", @kuda.table_style
    sign_in_with_household(@kuda, @household)
    assert_equal "scattered", table_style_on_table
  end

  test "the style persists per user and two members of one household see different styles" do
    sign_in_with_household(@kuda, @household)
    patch table_style_path, params: { table_style: "list" }
    assert_redirected_to settings_section_path("appearance", anchor: "table-style")
    assert_equal "list", @kuda.reload.table_style
    assert_equal "list", table_style_on_table
    sign_out

    sign_in_with_household(@rudo, @household)
    assert_equal "scattered", table_style_on_table
    patch table_style_path, params: { table_style: "neat" }
    assert_equal "neat", table_style_on_table
    sign_out

    sign_in_with_household(@kuda, @household)
    assert_equal "list", table_style_on_table
    assert_equal "neat", @rudo.reload.table_style
  end

  test "the style follows the user into their private pocket" do
    @kuda.update!(table_style: "neat")
    sign_in_with_household(@kuda, @household)
    get pocket_path
    follow_redirect!
    assert_select ".pocket-bar"
    assert_select "section.tbl[data-table-style=neat]"
  end

  test "saving from Settings answers with a Turbo Stream that swaps only the picker" do
    sign_in_with_household(@kuda, @household)
    patch table_style_path, params: { table_style: "neat" }, as: :turbo_stream
    assert_response :success
    assert_equal "neat", @kuda.reload.table_style
    assert_match %r{<turbo-stream action="replace" target="table-style">}, response.body
    assert_match "Saved. Your table is Neat.", response.body
    assert_match %r{value="neat" checked="checked"}, response.body
  end

  test "an unknown style is rejected and nothing is written" do
    sign_in_with_household(@kuda, @household)
    patch table_style_path, params: { table_style: "wonky" }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_match "Pick one of the table styles.", response.body
    patch table_style_path, params: { table_style: "wonky" }
    assert_redirected_to settings_section_path("appearance", anchor: "table-style")
    assert_equal "scattered", @kuda.reload.table_style
  end

  test "groups is offered with the other three and draws the table in sections" do
    sign_in_with_household(@kuda, @household)
    get settings_path
    assert_select "#table-style input[type=radio]", 4
    assert_select "#appearance h2", /Just for you/
    assert_select "#appearance #table-style h2", "Table style"
    # The Groups preview draws two sections (header + two envelopes, twice).
    assert_select "#table-style .tsp-groups i", 6
    assert_select "#table-style .tsp-neat i", 4

    patch table_style_path, params: { table_style: "groups" }
    assert_equal "groups", @kuda.reload.table_style
    assert_equal "groups", table_style_on_table
    get settings_path
    assert_select "#table-style input[value=groups][checked]"
  end

  test "signed out, the style can't be changed" do
    patch table_style_path, params: { table_style: "list" }
    assert_redirected_to new_session_path
    assert_equal "scattered", @kuda.reload.table_style
  end

  test "the card partial is identical whatever the viewer's style (R2)" do
    snapshot = Ledger::Snapshot.new(@household)
    envelope = env(@household, "Groceries")
    render_card = lambda do |viewer|
      # Render the way the broadcaster does: outside a request, locals only,
      # but with the viewer signed in, so a style branch would show up here.
      Current.set(session: viewer.sessions.create!) do
        ApplicationController.render(partial: "tables/envelope_card",
          locals: { envelope: envelope, household: @household, snapshot: snapshot })
      end
    end

    renders = User::TABLE_STYLES.map do |style|
      @kuda.update!(table_style: style)
      render_card.call(@kuda.reload)
    end
    assert_equal 1, renders.uniq.size
    assert_no_match "data-table-style", renders.first
    # One card serves every style: CSS lays it out as a card or a row.
    assert_match 'class="env-name"', renders.first
    assert_match 'class="meter"', renders.first
    assert_match %r{<a class="slot env-card"[^>]*href="/envelopes/#{envelope.id}"[^>]*data-turbo-frame="sheet"}, renders.first
  end

  test "the list row lives inside the card link that opens the sheet" do
    @kuda.update!(table_style: "list")
    sign_in_with_household(@kuda, @household)
    get root_path
    groceries = env(@household, "Groceries")
    assert_select "section.tbl[data-table-style=list] a.slot[href='/envelopes/#{groceries.id}'][data-turbo-frame=sheet]" do
      assert_select ".env-name .label", "Groceries"
      assert_select ".bal", "$50"
    end
  end
end
