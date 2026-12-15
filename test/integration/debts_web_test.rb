require "test_helper"

# "Paying off debt" on the web: outside debts and their history, the plan
# page with its remembered strategy and extra, and which Dura loans join it.
class DebtsWebTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 14, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family", goal_cents: 300_000)
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @household.piggy => 250_000, @groceries => 50_000 })
    sign_in_with_household(@rudo, @household)
  end

  teardown { travel_back }

  def add_debt!(name: "Visa", balance: "1000", rate: "12", minimum: "100", kind: "credit_card")
    post debts_path, params: { debt: { name: name, kind: kind, balance: balance, rate: rate, minimum_payment: minimum, lender: "First Bank" } }
    @household.debts.find_by!(name: name)
  end

  def open_loan!(kind:, user:, principal: 60_000, months: 6, **opts)
    loan = Loans::Request.call(household: @household, user: user, kind: kind, principal_cents: principal, months: months,
      rate_bps: 0, purpose: "#{kind} loan", **opts)
    Loans::Approve.call(loan: loan, user: user == @rudo ? @tendai : @rudo)
    loan.reload
  end

  test "an empty plan invites the first debt; entry points lead here" do
    get debt_plan_path
    assert_response :success
    assert_select "#debt-free-by", "No debts in the plan yet"
    assert_select "a[href=?]", new_debt_path, text: /Add a debt/
    assert_select ".debt-note", /estimates from the figures you entered.*Nothing here moves money/
    assert_select "form.debt-controls", 0

    get loans_path
    assert_select "a#loans-debt-plan[href=?]", debt_plan_path
  end

  test "add a debt and see the headline, the order and the comparison" do
    get new_debt_path
    assert_response :success
    debt = add_debt!
    assert_redirected_to debt_plan_path
    follow_redirect!
    assert_select ".flash", /Added Visa.*nothing moved/
    # The worked example in Debts::PlanTest: 11 months from January 2027.
    assert_select "#debt-free-by", "Debt-free by November 2027"
    assert_select "#debt-comparison", /The same as paying the minimums only/
    assert_select "#plan-debt-#{debt.id}", /Paid off\s*November 2027/
    assert_select "#plan-debt-#{debt.id}", /\$58\.98 interest/
    assert_equal 1, @household.entries.count, "nothing moved"
  end

  test "changing the strategy and extra is remembered for the household and re-renders the plan" do
    add_debt!(name: "Visa", balance: "1000", rate: "24", minimum: "50")
    add_debt!(name: "Edgars", balance: "200", rate: "0", minimum: "20", kind: "store_account")

    patch debt_plan_path, params: { strategy: "smallest_balance", extra: "100" }, as: :turbo_stream
    assert_response :success
    assert_match 'turbo-stream action="replace" target="debt-plan-headline"', response.body
    assert_match 'turbo-stream action="replace" target="debt-plan-order"', response.body
    assert_no_match "debt_extra_range", response.body, "the slider stays put"
    assert_match "months sooner", response.body
    prefs = @household.reload.debt_plan
    assert_equal [ "smallest_balance", 10_000 ], [ prefs.strategy, prefs.extra_cents ]

    sign_in_with_household(@tendai, @household)
    get debt_plan_path
    assert_select "input[name=strategy][value=smallest_balance][checked]"
    assert_select "input#debt_extra[value='100']"
    assert_select ".debt-list li:first-child", /Edgars/

    patch debt_plan_path, params: { strategy: "highest_interest", extra: "" }
    assert_redirected_to debt_plan_path
    assert_equal [ "highest_interest", 0 ], [ @household.reload.debt_plan.strategy, @household.debt_plan.extra_cents ]

    patch debt_plan_path, params: { extra: "lots" }
    assert_redirected_to debt_plan_path
    follow_redirect!
    assert_select ".flash.alert", /must be an amount/
  end

  test "a minimum below the interest is called out and left out of the date" do
    debt = add_debt!(name: "Lender", balance: "1000", rate: "36", minimum: "30")
    get debt_plan_path
    assert_select "#debt-free-by", "None of these get paid off at their minimums"
    assert_select "#plan-debt-#{debt.id}.stuck", /Never paid off at \$30\.00 a month: the interest is \$30\.00 a month/
  end

  test "log a payment, also as a spend, correct the balance, archive and reopen" do
    debt = add_debt!(name: "Edgars", balance: "300", rate: "0", minimum: "50", kind: "store_account")
    get new_debt_payment_path(debt)
    assert_response :success
    assert_select "input#payment_amount[value='50']"

    post debt_payments_path(debt), params: { payment: { amount: "50" } }
    assert_redirected_to debt_path(debt)
    follow_redirect!
    assert_select ".flash", /\$250\.00 left on Edgars\. Nothing moved in your envelopes/
    assert_equal 50_000, @groceries.reload.balance_cents

    post debt_payments_path(debt), params: { payment: { amount: "50", record_spend_from: @groceries.id } }
    follow_redirect!
    assert_select ".flash", /The spend is recorded too/
    assert_equal 45_000, @groceries.reload.balance_cents
    assert_select ".debt-history a[href=?]", entry_path(debt.events.last.entry)

    post debt_payments_path(debt), params: { payment: { amount: "500" } }
    assert_response :unprocessable_entity
    assert_select ".err", /more than the \$200\.00 owed/

    post debt_balance_path(debt), params: { correction: { balance: "210", note: "Fee" } }
    follow_redirect!
    assert_select "#debt-balance", "$210.00"
    assert_select ".debt-history", /Rudo corrected the balance to \$210\.00/

    patch debt_path(debt), params: { debt: { name: "Edgars card", balance: "1" } }
    assert_equal [ "Edgars card", 21_000 ], debt.reload.then { [ it.name, it.balance_cents ] }

    post close_debt_path(debt, as: "archived")
    assert_redirected_to debt_plan_path
    follow_redirect!
    assert_select "details.closed", /Edgars card/
    post reopen_debt_path(debt)
    assert debt.reload.active?

    post close_debt_path(debt, as: "paid_off")
    assert debt.reload.paid_off?
    assert_equal 0, debt.balance_cents
  end

  test "a bad form re-renders with the errors" do
    post debts_path, params: { debt: { name: "", balance: "x" } }
    assert_response :unprocessable_entity
    assert_select ".err", /Name can't be blank/
  end

  test "joint loans and my own personal loans join the plan; another member's personal loan doesn't" do
    joint = open_loan!(kind: :joint, user: @tendai, destination_envelope_id: @groceries.id)
    mine = open_loan!(kind: :personal, user: @rudo, principal: 30_000, months: 3)
    theirs = open_loan!(kind: :personal, user: @tendai, principal: 40_000, months: 4)

    get debt_plan_path
    assert_select "#plan-loan-#{joint.id}", /Dura loan/
    assert_select "#plan-loan-#{joint.id} a[href=?]", loan_path(joint)
    assert_select "#plan-loan-#{mine.id}", /\$300\.00/
    assert_select "#plan-loan-#{theirs.id}", 0
    assert_select ".note", /Paying one early brings its date forward but saves no interest/
    # $600.00 over 6 and $300.00 over 3: $200.00 a month. Jan-Mar pay $100.00 each; from
    # April the $100.00 freed by the paid-off loan rolls into the joint one
    # ($300.00 left: $200.00 in April, $100.00 in May). Minimums only: June.
    assert_select "#debt-free-by", "Debt-free by May 2027"
    assert_select "#debt-comparison", /1 month sooner and \$0\.00 less interest/

    sign_in_with_household(@tendai, @household)
    get debt_plan_path
    assert_select "#plan-loan-#{theirs.id}"
    assert_select "#plan-loan-#{mine.id}", 0
  end

  test "a private pocket plans its own debts and no loans" do
    open_loan!(kind: :joint, user: @tendai, destination_envelope_id: @groceries.id)
    get pocket_path
    get debt_plan_path
    assert_response :success
    assert_select "#debt-free-by", "No debts in the plan yet"
  end

  test "both strategies side by side, the chosen one checked, and a payoff chart against minimums only" do
    add_debt!(name: "Visa", balance: "1000", rate: "24", minimum: "50")
    add_debt!(name: "Edgars", balance: "200", rate: "0", minimum: "20", kind: "store_account")
    get debt_plan_path
    assert_select "#strategy-highest_interest input[checked]"
    assert_select "#strategy-smallest_balance", /Debt-free\s*\w+ \d{4}/
    assert_select "#strategy-smallest_balance", /First cleared:\s*Edgars/
    assert_select "#payoff-chart svg[role=img][aria-label^=?]", "Total owed falls from $1,200.00 to nothing by"
    assert_select "#payoff-chart path.pc-line[d^=M0]"
    assert_select "#payoff-chart path.pc-base"

    patch debt_plan_path, params: { strategy: "smallest_balance", extra: "50" }, as: :turbo_stream
    assert_match 'target="debt-plan-strategies"', response.body
    assert_match(/id="strategy-smallest_balance".*?checked/m, response.body)
  end

  test "a debt page: one primary action, the rest in a menu, progress from what was owed" do
    debt = add_debt!(name: "Visa", balance: "1000", rate: "0", minimum: "100")
    Debts::Pay.call(debt: debt, user: @rudo, amount_cents: 25_000)
    get debt_path(debt)
    assert_select "#debt-balance", "$750.00"
    assert_select "#log-payment.btn.pri"
    assert_select ".summary-card .btn.pri", 1
    assert_select "#debt-more .more-pop", text: /Correct the balance.*Edit details.*Mark paid off.*Archive/m
    assert_select ".summary-card .meter[aria-label=?]", "25% paid off"
    assert_select ".stat-foot", /\$250\.00 paid of \$1,000\.00/
  end
end
