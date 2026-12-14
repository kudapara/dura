require "test_helper"

# Legal E-2 spec: "no LLM call when the K-5 rule says no". RubyLLM.chat is
# replaced by a recorder; when the gate says no it must never be reached.
# When it says yes, the fake chat records what would have been sent, so the
# Q-7 minimisation can be checked too.
class AiConsentCallSitesTest < ActiveSupport::TestCase
  class FakeChat
    attr_reader :instructions

    def initialize(reply)
      @reply, @instructions = reply, +""
    end

    def with_instructions(text, **) = tap { @instructions << text << "\n" }
    def with_tools(*) = self
    def with_temperature(*) = self
    def with_max_output_tokens(*) = self
    def with_schema(*) = self
    def add_message(**) = self

    def ask(*, **)
      Struct.new(:content).new(@reply)
    end
  end

  setup do
    @household = create_household
    @owner = owner_of(@household)
    @partner = create_user("Rudo")
    @household.memberships.create!(user: @partner, role: "member")
    cash_in!(@household, { env(@household, "Groceries") => 5_000 })
    spend!(@household, env(@household, "Groceries"), 700, user: @owner, note: "Owner's private note")
    spend!(@household, env(@household, "Groceries"), 300, user: @partner, note: "Rudo shopping note")
    @chats = []
  end

  def with_llm(reply = "Fine.")
    original = RubyLLM.method(:chat)
    chats = @chats
    RubyLLM.define_singleton_method(:chat) { |**| FakeChat.new(reply).tap { chats << it } }
    with_coach_configured(true) { yield }
  ensure
    RubyLLM.define_singleton_method(:chat, original)
  end

  test "weekly check-in: no LLM call when no current member has AI on" do
    with_llm { Coach::WeeklyInsightJob.perform_now(@household.id) }
    assert_empty @chats
    assert_equal 0, @household.insights.count
  end

  test "weekly check-in: one member's yes runs it, and names only that member (Q-7)" do
    give_ai_consent!(@partner)
    with_llm("Groceries look fine.") { Coach::WeeklyInsightJob.perform_now(@household.id) }
    assert_equal 1, @chats.size
    assert_equal "Groceries look fine.", @household.insights.last.content

    data = JSON.parse(@chats.first.instructions[/Household data \(JSON\):\n(.*)/, 1])
    assert_equal [ "another member", "Rudo" ], data["members"]
    assert_includes data["recent_entries"].map { it["by"] }, "another member"
    assert_not_includes @chats.first.instructions, @owner.first_name
    assert_not_includes @chats.first.instructions, "Owner's private note"
    assert_includes @chats.first.instructions, "Rudo shopping note"
  end

  test "weekly check-in stops once the last consenting member leaves (Q-5)" do
    give_ai_consent!(@partner)
    @household.memberships.find_by!(user: @partner).destroy!
    with_llm { Coach::WeeklyInsightJob.perform_now(@household.id) }
    assert_empty @chats
  end

  test "coach chat: no LLM call for an asker without AI, even when a partner has it on" do
    give_ai_consent!(@partner)
    CoachMessage.create!(household: @household, user: @owner, role: "user", content: "Hi")
    reply = CoachMessage.create!(household: @household, user: @owner, role: "assistant", status: "pending")
    with_llm { Coach::ReplyJob.perform_now(reply.id) }
    assert_empty @chats
    assert_equal "ai_off", reply.reload.status
    assert_equal AiGate::OFF_MESSAGE, reply.content
  end

  test "coach chat: withdrawing between question and answer stops the call" do
    give_ai_consent!(@owner)
    CoachMessage.create!(household: @household, user: @owner, role: "user", content: "Hi")
    reply = CoachMessage.create!(household: @household, user: @owner, role: "assistant", status: "pending")
    Consents::Withdraw.call(user: @owner, kind: :ai)
    with_llm { Coach::ReplyJob.perform_now(reply.id) }
    assert_empty @chats
    assert_equal "ai_off", reply.reload.status
  end

  test "coach chat: the asker's own yes runs it with the full household context" do
    give_ai_consent!(@owner)
    CoachMessage.create!(household: @household, user: @owner, role: "user", content: "Hi")
    reply = CoachMessage.create!(household: @household, user: @owner, role: "assistant", status: "pending")
    with_llm("Hello.") { Coach::ReplyJob.perform_now(reply.id) }
    assert_equal 1, @chats.size
    assert_equal "done", reply.reload.status
  end

  def read(scan)
    configured = Receipts.method(:configured?)
    Receipts.define_singleton_method(:configured?) { true }
    with_llm({ "is_receipt" => true, "merchant" => "OK", "date" => "", "currency" => "USD", "total" => 1,
               "items" => [ { "name" => "Bread", "amount" => 1, "envelope" => "Groceries" } ] }) { Receipts::Reader.call(scan) }
  ensure
    Receipts.define_singleton_method(:configured?, configured)
  end

  test "uploaded receipt: read only on the uploader's own yes" do
    give_ai_consent!(@partner)
    scan = @household.receipt_scans.create!(user: @owner, source: "camera", email_text: "Bread 1.00")
    read(scan)
    assert_empty @chats
    assert scan.reload.failed?
    assert_match AiGate::OFF_MESSAGE, scan.error

    mine = @household.receipt_scans.create!(user: @partner, source: "camera", email_text: "Bread 1.00")
    read(mine)
    assert_equal 1, @chats.size
    assert mine.reload.ready?
  end

  test "emailed receipt: household background, any current member's yes" do
    scan = @household.receipt_scans.create!(user: @owner, source: "email", email_text: "Bread 1.00")
    read(scan)
    assert_empty @chats
    assert scan.reload.failed?

    give_ai_consent!(@partner)
    again = @household.receipt_scans.create!(user: @owner, source: "email", email_text: "Bread 1.00")
    read(again)
    assert_equal 1, @chats.size
  end

  test "receipt on a spend: extract only on the recorder's own yes" do
    give_ai_consent!(@partner)
    entry = spend!(@household, env(@household, "Groceries"), 100, user: @owner)
    entry.receipts.attach(io: file_fixture("receipt.png").open, filename: "r.png", content_type: "image/png")
    with_receipt_reading { with_llm({ "total" => 1 }) { Receipts::ExtractJob.perform_now(entry.id) } }
    assert_empty @chats

    give_ai_consent!(@owner)
    with_receipt_reading { with_llm({ "total" => 1 }) { Receipts::ExtractJob.perform_now(entry.id) } }
    assert_equal 1, @chats.size
  end

  def with_receipt_reading
    before = Rails.configuration.x.receipt_reading
    Rails.configuration.x.receipt_reading = true
    yield
  ensure
    Rails.configuration.x.receipt_reading = before
  end
end
