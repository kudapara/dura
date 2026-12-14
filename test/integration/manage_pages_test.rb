require "test_helper"

# Members and funding sources: one row each, the actions that make sense for
# the viewer, nothing that can only fail.
class ManagePagesTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
  end

  test "a sole owner sees no Leave, and is told why; a member can leave" do
    sign_in_as @rudo
    get memberships_path
    assert_select "#invite-someone h2", "Invite someone"
    assert_select ".member-row", 2
    assert_select "##{ActionView::RecordIdentifier.dom_id(@household.memberships.find_by(user: @rudo))} button", text: "Leave", count: 0
    assert_select "#sole-owner-note", /only owner/
    assert_select ".more-menu button", text: "Make owner"
    assert_select ".more-menu button", text: "Remove"

    sign_in_as @tendai
    get memberships_path
    assert_select "button", text: "Leave"
    assert_select ".more-menu", 0
    assert_select "#invite-someone", 0
  end

  test "funding sources: rename in place, archive, restore, each with a message" do
    sign_in_as @rudo
    source = @household.funding_sources.first
    get funding_sources_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(source)}" do
      assert_select "details.fs-rename input[name='funding_source[name]'][value=?]", source.name
      assert_select "button[aria-label=?]", "Archive #{source.name}"
    end

    patch funding_source_path(source), params: { funding_source: { name: "EcoCash" } }
    follow_redirect!
    assert_select ".flash", "Renamed to EcoCash."

    delete funding_source_path(source)
    follow_redirect!
    assert_select ".flash", /EcoCash archived/
    assert_select "#sources-archived button[aria-label=?]", "Restore EcoCash"

    patch funding_source_path(source, restore: 1)
    follow_redirect!
    assert_select ".flash", "EcoCash is back."
    assert_select "#sources-archived", 0
  end
end
