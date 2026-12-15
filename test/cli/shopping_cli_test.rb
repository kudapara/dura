require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# `dura shopping`: list picking, item names that won't guess, and what each
# subcommand sends. The API itself is covered in grocery_lists_api_test.rb.
class ShoppingCliTest < ActiveSupport::TestCase
  class FakeClient
    attr_reader :requests

    def initialize(responses) = (@responses = responses; @requests = [])
    def get(path, query = {}) = respond("GET", path, query)
    def post(path, body = {}, files: nil) = respond("POST", path, body)
    def patch(path, body = {}) = respond("PATCH", path, body)
    def delete(path) = respond("DELETE", path, nil)

    def respond(method, path, payload)
      @requests << [ method, path, payload ]
      @responses.fetch("#{method} #{path}") { raise "unexpected #{method} #{path}" }
    end
  end

  ENVELOPES = [ { "id" => 1, "name" => "Groceries", "kind" => "envelope" }, { "id" => 2, "name" => "Transport", "kind" => "envelope" } ].freeze
  LIST = { "id" => 4, "name" => "Groceries", "envelope_name" => "Groceries", "summary" => {
    "items_to_buy" => 1, "items_ticked" => 1, "items_without_estimate" => 1, "still_to_buy" => "$0", "ticked_estimate" => "$1.20",
    "envelope_cash_left" => "$50", "envelope_budget_left" => "$120", "over_envelope_cash" => false } }.freeze
  ITEMS = [
    { "id" => 11, "name" => "Bread", "aisle_name" => "Pantry", "ticked" => true, "estimate_cents" => 120, "estimate" => "$1.20",
      "estimate_source" => "history", "ticked_by" => { "first_name" => "Rudo" } },
    { "id" => 12, "name" => "Rice", "quantity" => "2 kg", "aisle_name" => "Pantry", "ticked" => false, "claimed_by" => { "first_name" => "Tafadzwa" } }
  ].freeze

  setup do
    @dir = Dir.mktmpdir
    @config = Dura::Config.new(File.join(@dir, "config.json"))
    @config.save(token: "dura_x", household_id: 9)
  end

  teardown { FileUtils.remove_entry(@dir) }

  def run_cli(*argv, client:)
    out, err = StringIO.new, StringIO.new
    cli = Dura::CLI.new(argv, out: out, err: err, config: @config)
    cli.instance_variable_set(:@client, client)
    [ cli.run, out.string, err.string ]
  end

  def client(extra = {}, lists: [ LIST ])
    FakeClient.new({ "GET /households/9/grocery_lists" => { "data" => lists },
      "GET /households/9/grocery_lists/4/items" => { "data" => ITEMS },
      "GET /households/9/envelopes" => { "data" => ENVELOPES } }.merge(extra))
  end

  test "shows the only list by aisle with the trolley" do
    c = client({ "GET /households/9/grocery_lists/4" => { "data" => LIST.merge("items" => ITEMS) } })
    code, out, err = run_cli("--human", "shopping", client: c)
    assert_equal 0, code, err
    assert_includes out, "Groceries: ~$0 still to buy (estimates, not quotes)"
    assert_includes out, "$50 left in Groceries, $120 of its budget left this month"
    assert_includes out, "#12    Rice (2 kg)  → Tafadzwa is getting it"
    assert_includes out, "In the trolley (1, ~$1.20)"
    assert_includes out, "~$1.20 from your receipts  ✓ Rudo"
  end

  test "several lists need --list; add sends the item as typed" do
    two = [ LIST, LIST.merge("id" => 5, "name" => "Month-end bulk shop") ]
    code, _out, err = run_cli("shopping", "add", "bread", client: client(lists: two))
    assert_equal 2, code
    assert_match "Pick one with --list", err

    c = client({ "POST /households/9/grocery_lists/5/items" => { "data" => { "id" => 30, "name" => "Cooking oil", "aisle_name" => "Pantry" } } }, lists: two)
    code, out, err = run_cli("--human", "shopping", "--list", "bulk", "add", "Cooking", "oil", "--qty", "2 L", "--estimate", "4.50", client: c)
    assert_equal 0, code, err
    assert_includes out, "✓ Added Cooking oil to Month-end bulk shop (Pantry) #30"
    assert_equal [ "POST", "/households/9/grocery_lists/5/items", { name: "Cooking oil", quantity: "2 L", estimate: "4.50" } ], c.requests.last
  end

  test "claim, tick and remove resolve items by name; finish sends the amount and whose cash" do
    c = client({
      "POST /households/9/grocery_lists/4/items/12/claim" => { "data" => { "name" => "Rice" } },
      "DELETE /households/9/grocery_lists/4/items/11/tick" => { "data" => { "name" => "Bread" } },
      "POST /households/9/grocery_lists/4/finish" => { "data" => { "entry" => { "id" => 7, "summary" => "Spent $5 from Groceries" },
        "envelopes" => [], "list" => { "summary" => { "items_to_buy" => 1 } } } }
    })
    assert_equal 0, run_cli("--human", "shopping", "claim", "rice", client: c).first
    assert_equal [ "POST", "/households/9/grocery_lists/4/items/12/claim", {} ], c.requests.last
    assert_equal 0, run_cli("--human", "shopping", "untick", "11", client: c).first
    assert_equal [ "DELETE", "/households/9/grocery_lists/4/items/11/tick", nil ], c.requests.last

    code, out, err = run_cli("--human", "shopping", "finish", "5", "--from", "transport", client: c)
    assert_equal 0, code, err
    assert_includes out, "✓ Spent $5 from Groceries  (entry #7)"
    assert_includes out, "1 still on Groceries for next time."
    assert_equal [ "POST", "/households/9/grocery_lists/4/finish", { paid_from_envelope_id: 2, amount: "5" } ], c.requests.last

    code, _out, err = run_cli("shopping", "tick", "br", client: c)
    assert_equal 2, code, "two letters never pick an item"
    assert_match "No item called", err
  end
end
