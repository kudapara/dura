require "test_helper"

class DebtTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
  end

  def build(**attrs)
    @household.debts.new({ name: "Visa", kind: "credit_card", balance: "1200.50", rate: "24.5", minimum_payment: "60",
      created_by: @user }.merge(attrs))
  end

  test "reads money and the rate the way people type them" do
    debt = build
    assert debt.valid?, debt.errors.full_messages.to_sentence
    assert_equal 120_050, debt.balance_cents
    assert_equal 2_450, debt.rate_bps
    assert_equal 6_000, debt.minimum_payment_cents
    assert_equal "24.5% a year", debt.rate_label
    assert_equal "Credit card", debt.kind_label
    assert_equal "24.5", debt.rate
  end

  test "a blank rate and minimum are zero" do
    debt = build(rate: "", minimum_payment: "")
    assert debt.valid?
    assert_equal 0, debt.rate_bps
    assert_equal 0, debt.minimum_payment_cents
    assert_equal "0% (no interest)", debt.rate_label
  end

  test "refuses what can't be right" do
    assert_not build(name: " ").valid?
    assert_not build(balance: "lots").valid?
    assert_not build(balance: "-5").valid?
    assert_not build(rate: "abc").valid?
    assert_not build(rate: "1000.01").valid?
    assert_not build(minimum_payment: "x").valid?
    assert_not build(kind: "mortgage").valid?
    assert_not build(due_day: 32).valid?
    assert_not build(name: "x" * 61).valid?
    assert build(due_day: 31, lender: "  First  Bank ").tap(&:validate).then { it.lender == "First Bank" }
  end

  test "the database refuses a negative balance too" do
    debt = build.tap(&:save!)
    assert_raises(ActiveRecord::StatementInvalid) { debt.update_column(:balance_cents, -1) }
  end

  test "its plan item carries the figures as entered" do
    debt = build.tap(&:save!)
    item = debt.plan_item
    assert_equal "debt-#{debt.id}", item.key
    assert_equal 120_050, item.balance_cents
    assert_equal 2_450, item.annual_rate_bps
    assert_equal 6_000, item.minimum_cents
    assert_not item.flat?
    assert_equal 2_451, debt.monthly_interest_cents # 1200.50 x 24.5% / 12 = 24.510... -> $24.51
  end
end
