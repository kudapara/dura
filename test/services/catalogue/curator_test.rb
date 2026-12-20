require "test_helper"

# The AI side of the catalogue: the curator (which names are the same thing,
# the aisle, need or nice-to-have) and the coach's reads and its "what was
# that spend" card. The model is a fake chat: no network.
class CatalogueCuratorTest < ActiveSupport::TestCase
  class FakeChat
    Response = Struct.new(:content, :tokens)
    Tokens = Struct.new(:input, :output)
    attr_reader :question

    def initialize(reply) = @reply = reply
    def with_instructions(*) = self
    def with_schema(*) = self
    def with_temperature(*) = self

    def ask(question)
      @question = question
      Response.new(@reply, Tokens.new(100, 20))
    end
  end

  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = give_ai_consent!(owner_of(@household))
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 100_000 })
    @configured = Receipts.method(:configured?)
    Receipts.define_singleton_method(:configured?) { true }
  end

  teardown { Receipts.define_singleton_method(:configured?, @configured) }

  def itemise(text, cents = 1_000)
    Catalogue::Itemise.call(entry: spend!(@household, @groceries, cents), items: Catalogue::Itemise.parse(text))
  end

  def curate_with(items)
    chat = FakeChat.new({ "items" => items })
    original = AiGate.method(:chat)
    AiGate.define_singleton_method(:chat) { |**| chat }
    [ Catalogue::Curator.call(@household), chat ]
  ensure
    AiGate.define_singleton_method(:chat, original)
  end

  def answer(item, same_as: "", name: item, aisle: "other", necessity: "unsure")
    { "item" => item, "same_as" => same_as, "name" => name, "aisle" => aisle, "necessity" => necessity }
  end

  def product(name) = @household.products.find_by!(name: name)

  test "new products queue the curator once the purchase is saved" do
    assert_enqueued_with(job: Catalogue::CurateJob, args: [ @household.id ]) { itemise("Orange crush 4") }
  end

  test "the curator names, files and tags new products, and only names leave" do
    itemise("orange crush 4\nBAKERS INN LOAF 2\nKettle")
    count, chat = curate_with([
      answer("Orange crush", aisle: "pantry", necessity: "nice"),
      answer("Bakers inn loaf", name: "Bread", aisle: "pantry", necessity: "need"),
      answer("Kettle")
    ])

    assert_equal 3, count
    assert_equal "NEW items:\n- Orange crush\n- Bakers inn loaf\n- Kettle\n", chat.question, "names only: no amounts, dates or people"
    assert_equal [ "pantry", "nice" ], product("Orange crush").slice(:aisle, :suggested_necessity).values
    bread = product("Bread")
    assert_equal [ "baker inn", "need" ], [ bread.key, bread.suggested_necessity ], "renamed for people; the old name still lands on it"
    assert_equal [ nil, true ], [ product("Kettle").suggested_necessity, product("Kettle").curated_at.present? ]
    assert_equal [ nil, true ], Catalogue::Necessity.for(product("Kettle")), "unsure stays unsure once the model has looked"
    assert_equal [ "nice", true ], Catalogue::Necessity.for(product("Orange crush"))
    assert_equal 0, Catalogue::Curator.call(@household), "nothing is asked twice"
  end

  test "a new name for something already bought is merged, and later purchases follow" do
    itemise("Orange crush 4")
    curate_with([ answer("Orange crush", necessity: "nice") ])
    itemise("Mazoe orange crush 2L 5\nMazowe orange 3")

    _, chat = curate_with([
      answer("Mazoe orange crush", same_as: "Orange crush"),
      answer("Mazowe orange", name: "Orange crush")
    ])

    assert_match "EXISTING list:\n- Orange crush", chat.question
    assert_equal [ "Orange crush" ], @household.products.pluck(:name)
    assert_equal 3, product("Orange crush").purchase_lines.count
    itemise("MAZOE ORANGE CRUSH 6")
    assert_equal 4, product("Orange crush").purchase_lines.count
  end

  test "a member's own choice is never changed" do
    itemise("Chocolate 3")
    product("Chocolate").update!(necessity: "need")
    curate_with([ answer("Chocolate", necessity: "nice") ])
    assert_equal [ "need", false ], Catalogue::Necessity.for(product("Chocolate"))
  end

  test "with AI off nothing is sent and the rules stand" do
    Consents::Withdraw.call(user: @rudo, kind: :ai)
    itemise("Chocolate 3")
    count, chat = curate_with([ answer("Chocolate", necessity: "need") ])
    assert_equal 0, count
    assert_nil chat.question
    assert_nil product("Chocolate").curated_at
    assert_equal [ "nice", true ], Catalogue::Necessity.for(product("Chocolate")), "the keyword guess"
  end

  test "a reply the model got wrong is skipped, never fatal" do
    itemise("Bread 2\nMilk 2")
    count, = curate_with([ answer("Bread", same_as: "Something that does not exist", aisle: "nowhere", necessity: "maybe"), answer("Soap") ])
    assert_equal 2, count
    assert_equal [ "pantry", nil ], product("Bread").slice(:aisle, :suggested_necessity).values
    assert product("Milk").curated_at.present?
  end

  test "the coach reads what the household buys, in the chat and the weekly check-in" do
    itemise("Chocolate 3\nBread 2", 500)
    spend!(@household, @groceries, 500)
    background = Coach::Tools.for(@household).to_h { [ it.name, it ] }
    assert background.key?("what_we_buy") && background.key?("item_purchases")

    result = background["what_we_buy"].execute
    assert_equal 50, result.dig(:last_90_days, :itemised_share_percent)
    assert_equal %w[Chocolate Bread], result[:top_items].map { it[:name] }

    bread = background["item_purchases"].execute(item: "bread")
    assert_equal [ "Bread", 1, 2.0 ], [ bread[:item], bread[:times_bought], bread[:usual_price].to_f ]
    assert_match "has not bought anything called", background["item_purchases"].execute(item: "caviar")[:error]
  end

  test "the coach drafts what a spend was, and confirming lists it without touching the money" do
    entry = spend!(@household, @groceries, 1_000, note: "Market")
    type = Coach::Proposals::ItemiseSpend
    line = type.from_tool({ amount: 10, items: "tomatoes 2.50\nonions" }, household: @household, user: @rudo)
    assert line.valid?, line.errors.full_messages.to_sentence
    assert_match(/List what the \$10\.00 spend from .*Groceries on .* was: tomatoes and onions/, line.summary)
    assert_includes line.detail, "The spend and every balance stay as they are."

    balance = @groceries.reload.balance_cents
    restored = Coach::Proposals.load(line.to_payload, household: @household, user: @rudo)
    assert_match "Listed 2 items", restored.apply!["text"]
    assert_equal [ [ "Tomatoes", 250 ], [ "Onions", 750 ] ], entry.purchase_lines.order(:id).map { [ it.product.name, it.amount_cents ] }
    assert_equal balance, @groceries.reload.balance_cents

    assert_match "There is no spend of $99.00", type.from_tool({ amount: 99, items: "x" }, household: @household, user: @rudo)
    too_much = type.from_tool({ amount: 10, items: "beef 20" }, household: @household, user: @rudo)
    assert_not too_much.valid?
    spend!(@household, @groceries, 1_000, occurred_at: 3.days.ago)
    assert_match "Several spends are $10.00", type.from_tool({ amount: 10, items: "x" }, household: @household, user: @rudo)
  end
end
