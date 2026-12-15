require "test_helper"

# Loan terms and schedule math (N4, N6, AE1).
class LoanTest < ActiveSupport::TestCase
  test "AE1: $2,000.00 over 12 months at 10% flat is $2,200.00: 11 x $183.33 and a final $183.37" do
    interest = Loan.interest_for(200_000, Loan.parse_rate("10"))
    assert_equal 20_000, interest
    plan = Loans::Schedule.plan(200_000 + interest, 12, Date.new(2026, 11, 1))
    assert_equal [ 18_333 ] * 11 + [ 18_337 ], plan.map(&:last)
    assert_equal 220_000, plan.sum(&:last)
    assert_equal Date.new(2026, 11, 1), plan.first.first
    assert_equal Date.new(2027, 10, 1), plan.last.first
  end

  test "an even split has no remainder; one month is the whole total" do
    assert_equal [ 4_000, 4_000 ], Loans::Schedule.plan(8_000, 2, Date.new(2026, 11, 1)).map(&:last)
    assert_equal [ 999 ], Loans::Schedule.plan(999, 1, Date.new(2026, 11, 1)).map(&:last)
  end

  test "interest rounds half up to the cent" do
    assert_equal 1, Loan.interest_for(5, 1_000)   # 0.5c
    assert_equal 0, Loan.interest_for(4, 1_000)   # 0.4c
    assert_equal 333, Loan.interest_for(3_333, 1_000)
  end

  test "rates parse to basis points; nonsense is nil; blank is 0 (L-5: no default but zero)" do
    assert_equal 1_000, Loan.parse_rate("10")
    assert_equal 250, Loan.parse_rate("2.5")
    assert_equal 1_275, Loan.parse_rate("12.75%")
    assert_equal 0, Loan.parse_rate("")
    assert_nil Loan.parse_rate("ten")
    assert_nil Loan.parse_rate("1.234")
    assert_nil Loan.parse_rate("-5")
  end

  test "L-3 / N21: the annual equivalent is the APR of the schedule" do
    assert_equal 1_800, Loan.annual_equivalent_bps(200_000, 1_000, 12), "10% flat over 12 months is about 18% a year"
    assert_equal 11_500, Loan.annual_equivalent_bps(60_000, 2_500, 4), "25% over 4 months is about 115% a year"
    assert_equal 0, Loan.annual_equivalent_bps(200_000, 0, 12), "0% is 0%"
    assert_equal 12_000, Loan.annual_equivalent_bps(10_000, 1_000, 1), "one payment: 10% a month"
    assert_equal 120_000, Loan.annual_equivalent_bps(1_000, 10_000, 1), "the cap: 100% over a month"
    assert_equal "10%", Loan.format_rate(1_000)
    assert_equal "2.5%", Loan.format_rate(250)
  end

  # Legal P1-1: the warning compares the APR before rounding, against 5% a year.
  # One payment a month after payout: APR = 12 x interest / principal, exactly.
  test "Legal P1-1: warn above 5.00% a year, compared before rounding" do
    assert_equal 500, Loan::ANNUAL_WARNING_BPS
    # $120.00 at 0.42% flat over 1 month: 50c interest, exactly 5.00% a year.
    assert_equal 50, Loan.interest_for(12_000, 42)
    assert_not Loan.apr_exceeds_warning?(12_000, 42, 1), "exactly 5.00% does not warn"
    # $119.76 at 0.42%: 50c interest, 12 x 50 / 11,976 = 5.01% a year.
    assert_equal 50, Loan.interest_for(11_976, 42)
    assert Loan.apr_exceeds_warning?(11_976, 42, 1), "5.01% warns"
    # $100.00 at 0.45%: 45c, 5.4% a year. Shown as "about 5%", and still warns.
    assert_equal 500, Loan.annual_equivalent_bps(10_000, 45, 1)
    assert_equal "5%", Loan.format_rate(Loan.annual_equivalent_bps(10_000, 45, 1))
    assert Loan.apr_exceeds_warning?(10_000, 45, 1), "5.4% warns though it shows about 5%"
    # Over several months too: 10% flat over 12 months is about 18% a year.
    assert Loan.apr_exceeds_warning?(200_000, 1_000, 12)
    assert_not Loan.apr_exceeds_warning?(200_000, 0, 12), "0% never warns"
    assert_not Loan.apr_exceeds_warning?(200_000, 400, 60), "4% flat over 5 years is about 1.6% a year"
  end

  test "Legal P1-3: only a personal loan warns; a joint loan keeps the APR line alone" do
    personal = Loan.new(kind: "personal", principal_cents: 10_000, rate_bps: 45, months: 1)
    joint = Loan.new(kind: "joint", principal_cents: 10_000, rate_bps: 45, months: 1)
    assert personal.high_annual_rate?
    assert_not joint.high_annual_rate?
    assert_equal "0.45%, about 5% a year (APR)", Loan.rate_line(joint.rate_bps, joint.annual_equivalent_bps)
    assert_not Loan.new(kind: "personal", principal_cents: 12_000, rate_bps: 42, months: 1).high_annual_rate?
    assert Loan.new(kind: "personal", principal_cents: 200_000, rate_bps: 1_000, months: 12).high_annual_rate?
    assert_not Loan.new(kind: "joint", principal_cents: 200_000, rate_bps: 1_000, months: 12).high_annual_rate?
  end

  test "due dates fall on the household's month-start day" do
    household = Household.new(month_start_day: 25, time_zone: "Africa/Harare")
    assert_equal Date.new(2026, 11, 25), Loans::Schedule.due_on_for(household, Date.new(2026, 11, 3))
    assert_equal Date.new(2026, 11, 25), Loans::Schedule.due_on_for(household, Date.new(2026, 11, 25))
    assert_equal Date.new(2026, 12, 25), Loans::Schedule.due_on_for(household, Date.new(2026, 11, 26))
  end

  test "the database refuses interest above the principal and a total that isn't principal + interest" do
    household = create_household
    user = owner_of(household)
    base = { kind: "joint", requested_by: user, destination_envelope: env(household, "Groceries"),
             principal_cents: 1_000, months: 2, start_on: Date.current }
    assert_raises(ActiveRecord::StatementInvalid) do
      Loan.transaction(requires_new: true) { household.loans.new(base.merge(rate_bps: 10_000, interest_cents: 1_001, total_cents: 2_001)).save!(validate: false) }
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      Loan.transaction(requires_new: true) { household.loans.new(base.merge(rate_bps: 0, interest_cents: 0, total_cents: 1_500)).save!(validate: false) }
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      Loan.transaction(requires_new: true) { household.loans.new(base.merge(kind: "personal", interest_cents: 0, total_cents: 1_000)).save!(validate: false) }
    end
  end

  test "N16: purpose, decision note and event notes are encrypted at rest" do
    household = create_household
    cash_in!(household, { household.piggy => 10_000 })
    rudo = owner_of(household)
    tendai = create_user("Tendai")
    household.memberships.create!(user: tendai, role: "member")
    loan = Loans::Request.call(household: household, user: rudo, kind: :joint, principal_cents: 1_000, months: 1,
      purpose: "School shoes", destination_envelope_id: env(household, "Groceries").id)
    Loans::Approve.call(loan: loan, user: tendai, note: "Fine by me")
    Loans::Repay.call(loan: loan, user: rudo, amount_cents: 500, from_envelope_id: env(household, "Groceries").id, note: "First half")

    raw = ActiveRecord::Base.connection.select_one("SELECT purpose, decision_note FROM loans WHERE id = #{loan.id}")
    assert_no_match(/School shoes/, raw["purpose"])
    assert_no_match(/Fine by me/, raw["decision_note"])
    notes = ActiveRecord::Base.connection.select_values("SELECT note FROM loan_events WHERE note IS NOT NULL")
    assert_equal 2, notes.size
    assert notes.none? { it.include?("Fine by me") || it.include?("First half") }
    assert_equal "School shoes", loan.reload.purpose
  end
end
