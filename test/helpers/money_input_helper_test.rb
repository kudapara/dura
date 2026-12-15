require "test_helper"

# The one money field (ApplicationHelper#money_input).
class MoneyInputHelperTest < ActionView::TestCase
  include ApplicationHelper

  setup { Current.household = nil }

  test "a visible currency prefix, the decimal keypad and tabular figures" do
    html = Nokogiri::HTML.fragment(money_input("spend[amount]", "12.5", id: "amt"))
    field = html.at_css(".money-field.money-md[data-controller=money-input]")
    assert field
    assert_equal "$", field.at_css(".cur[aria-hidden=true]").text
    input = field.at_css("input#amt.inp.money")
    assert_equal %w[decimal done off 12.5], %w[inputmode enterkeyhint autocomplete value].map { input[it] }
    assert_match "input->money-input#format", input["data-action"]
  end

  test "autofocus makes it the sheet's large amount; size can be set" do
    assert_match "money-lg", money_input("a", nil, autofocus: true)
    assert_match "money-sm", money_input("a", nil, size: :sm)
    assert_match "money-hero", money_input("a", nil, size: :hero)
  end

  test "a server error marks the field invalid and sits under it" do
    html = Nokogiri::HTML.fragment(money_input("a", "0", id: "a", error: "Amount must be more than zero."))
    input = html.at_css("input#a")
    assert_equal [ "true", "a_error" ], %w[aria-invalid aria-describedby].map { input[it] }
    assert_equal "Amount must be more than zero.", html.at_css("p#a_error.field-err[role=alert]").text
  end

  test "keeps the caller's own data and classes" do
    input = Nokogiri::HTML.fragment(money_input("a", nil, class: "inp extra", data: { spend_target: "amount", action: "input->spend#update" })).at_css("input")
    assert_equal "inp money extra", input["class"]
    assert_equal "amount", input["data-spend-target"]
    assert input["data-action"].start_with?("input->spend#update ")
  end

  test "the household's currency symbol" do
    Current.household = Household.new(currency_symbol: "R")
    assert_match %(<span class="cur" aria-hidden="true">R</span>), money_input("a")
  ensure
    Current.household = nil
  end
end
