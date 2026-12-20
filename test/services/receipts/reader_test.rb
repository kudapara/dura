require "test_helper"

# Receipts::Reader with several pages: every page goes to the model in one
# request, in upload order, as one receipt. The model is a fake chat (no
# network), like the other receipt tests.
class Receipts::ReaderTest < ActiveSupport::TestCase
  class FakeChat
    Response = Struct.new(:content, :tokens)
    Tokens = Struct.new(:input, :output)

    attr_reader :question, :files

    def initialize(reply) = @reply = reply
    def with_instructions(*) = self
    def with_schema(*) = self
    def with_temperature(*) = self

    def ask(question, with: nil)
      @question = question
      @files = Array(with).map { |path| { path: path, type: Receipts::Media.sniff(File.binread(path, 64)), exists: File.exist?(path) } }
      Response.new(@reply, Tokens.new(300, 40))
    end
  end

  setup do
    @household = create_household
    @user = give_ai_consent!(owner_of(@household))
    @groceries = env(@household, "Groceries")
    @configured = Receipts.method(:configured?)
    Receipts.define_singleton_method(:configured?) { true }
  end

  teardown do
    Receipts.define_singleton_method(:configured?, @configured)
  end

  def page(name, type)
    { io: file_fixture(name).open, filename: name, content_type: type, identify: false }
  end

  def reply
    { "is_receipt" => true, "merchant" => "OK Mart", "date" => "", "currency" => "USD", "total" => 5.7,
      "items" => [ { "name" => "Bread", "amount" => 1.2, "envelope" => "Groceries" }, { "name" => "Oil", "amount" => 4.5, "envelope" => "Groceries" } ] }
  end

  def read_with_fake(scan)
    chat = FakeChat.new(reply)
    original = AiGate.method(:chat)
    AiGate.define_singleton_method(:chat) { |**| chat }
    Receipts::Reader.call(scan)
    chat
  ensure
    AiGate.define_singleton_method(:chat, original)
  end

  test "all pages are read together as one receipt, in order, in one request" do
    scan = @household.receipt_scans.create!(user: @user, source: "camera", status: "reading",
      pages: [ page("receipt.jpg", "image/jpeg"), page("receipt.png", "image/png"), page("receipt.pdf", "application/pdf") ])

    chat = read_with_fake(scan)

    assert_equal [ "image/jpeg", "image/png", "application/pdf" ], chat.files.map { it[:type] }
    assert_match "It comes as 3 files, in order", chat.question
    assert_match "ONE receipt", chat.question
    scan.reload
    assert scan.ready?
    assert_equal [ "Bread", "Oil" ], scan.items.map(&:name)
    assert_equal 340, scan.tokens, "one request, counted once"
  end

  test "a HEIF page is sent to the model as a JPEG" do
    scan = @household.receipt_scans.create!(user: @user, source: "camera", status: "reading",
      pages: [ page("receipt.heif", "image/heif"), page("receipt.png", "image/png") ])

    chat = read_with_fake(scan)

    assert_equal [ "image/jpeg", "image/png" ], chat.files.map { it[:type] }
    assert scan.reload.ready?
  end

  test "one page reads as before" do
    scan = @household.receipt_scans.create!(user: @user, source: "camera", status: "reading", pages: [ page("receipt.png", "image/png") ])
    chat = read_with_fake(scan)
    assert_equal 1, chat.files.size
    assert_match(/Read this receipt\.\z/, chat.question)
  end

  test "without the uploader's AI consent nothing is sent, whatever the page count" do
    household = create_household(name: "No AI")
    scan = household.receipt_scans.create!(user: owner_of(household), source: "camera", status: "reading",
      pages: [ page("receipt.png", "image/png"), page("receipt.jpg", "image/jpeg") ])

    chat = read_with_fake(scan)

    assert_nil chat.question
    assert scan.reload.failed?
    assert_match AiGate::OFF_MESSAGE, scan.error
  end
  test "each line is described for the catalogue, and the catalogue itself is never sent to the model" do
    @household.products.create!(name: "Cooking oil", key: Catalogue::Naming.key("Cooking oil"), aisle: "pantry")
    scan = @household.receipt_scans.create!(user: @user, source: "email", status: "reading", email_text: "OK Mart receipt")
    described = reply.merge("items" => [
      { "name" => "Bakers Inn Bread 700g", "amount" => 2.4, "envelope" => "Groceries", "product" => "Bread", "quantity" => 2, "size" => "700g" },
      { "name" => "Bag levy", "amount" => 0.1, "envelope" => "Groceries", "product" => "", "quantity" => 1, "size" => "" },
      { "name" => "Oil", "amount" => 4.5, "envelope" => "Groceries" }
    ])
    define_singleton_method(:reply) { described }

    chat = read_with_fake(scan)

    assert_no_match(/Cooking oil/, chat.question, "the Privacy Notice lists what receipt reading receives; the catalogue is not on it")
    bread, levy, oil = scan.reload.items.to_a
    assert_equal [ "Bread", 2, "700g" ], [ bread.product_name, bread.quantity.to_i, bread.size ]
    assert_equal [ nil, 1, nil ], [ levy.product_name, levy.quantity.to_i, levy.size ]
    assert_equal [ nil, 1 ], [ oil.product_name, oil.quantity.to_i ], "a reply without the new fields still reads"
    assert_equal %w[name amount envelope product quantity size], Receipts::Reader.new(scan).schema.dig(:schema, :properties, :items, :items, :required)
  end
end
