require "test_helper"

# Loans from the piggy on the web (tmp/BRIEF.md S2): the piggy card, the
# Loans screen, asking and approving, the loan page, the cash-in repayment
# rows (household and pocket) and the forms on an open loan.
class LoansWebTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 28, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family", goal_cents: 300_000)
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @piggy => 250_000, @groceries => 20_000 })
  end

  teardown { travel_back }

  def this_month = @household.month_range.begin.to_date
  SEPT = Time.zone.local(2026, 9, 20, 12) # asked then, the plan starts 1 Oct: behind today

  def request!(principal = 200_000, user: @tendai, kind: :personal, months: 12, rate: "10", **opts)
    Loans::Request.call(household: @household, user: user, kind: kind, principal_cents: principal, months: months,
      rate_bps: Loan.parse_rate(rate), purpose: kind.to_s == "joint" ? "Date night" : "Phone", **opts)
  end

  def approved!(loan, by: @rudo)
    Loans::Approve.call(loan: loan, user: by)
    loan.reload
  end

  def pocket = @tendai.reload.pocket

  # --- Piggy card and Loans screen (R13, R14, N2, N9) -------------------------

  test "the piggy card shows cash and lent out separately; the sheet leads to Loans" do
    back_then(SEPT) { approved!(request!(200_000)) }
    sign_in_with_household(@rudo, @household)
    get root_path
    assert_select "#piggy_card", text: /\$500\.00 in cash of \$3,000\.00/
    assert_select "#piggy_card .lent", text: "Lent out $2,200.00, coming back"

    get piggy_path
    assert_select ".env-sheet-head .lent", text: /Lent out \$2,200\.00/
    assert_select "a[href=?]", new_loan_path, text: /Lend from the piggy/
    assert_select "a[href=?]", loans_path, text: /Loans/
  end

  test "Loans screen lists pending, behind, open and closed loans with the L-1 trio" do
    back_then(SEPT) { approved!(request!(200_000)) } # due 1 Oct, unpaid: behind
    request!(5_000, user: @rudo, kind: :joint, months: 1, rate: "0", destination_envelope_id: @groceries.id)
    sign_in_with_household(@rudo, @household)
    get loans_path
    assert_response :success
    assert_select ".pig-split .kv", text: /Cash in the piggy\s*\$500\.00/
    assert_select ".pig-split .kv", text: /Lent out\s*\$2,200\.00/
    assert_select "section[aria-label='Waiting for approval'] .loan-card", text: /Date night/ do
      assert_select "p.small", text: /The household wants to borrow, into Groceries/
      assert_select ".lpill", 0 # the section heading already says it
      assert_select ".kv", text: /Interest rate \(flat\)\s*0% \(no interest\)/
      assert_select ".kv", text: /APR/, count: 0
    end
    assert_select "section[aria-label=Behind] .loan-card", text: /Phone/ do
      assert_select ".kv", text: /Money lent\s*\$2,000\.00/
      assert_select ".kv", text: /Amount paid to borrower\s*\$2,000\.00/
      assert_select ".kv", text: /Interest rate \(flat\)\s*10%, about 18% a year \(APR\)/
      assert_select ".lpill.behind", text: "Behind"
      assert_select ".loan-progress", text: /Paid\s*\$0\.00.*Left\s*\$2,200\.00.*Behind since\s*1 Oct 2026/m
      assert_select ".loan-progress", text: /Next due/, count: 0
      assert_select "p.small", text: /Tendai borrowed, to their pocket/
    end
  end

  test "no Loans screen in a pocket or the sample household" do
    sign_in_with_household(@tendai, @household)
    get pocket_path
    get loans_path
    assert_response :not_found

    sign_in_with_household(@rudo, @household)
    post demo_households_path
    get loans_path
    assert_response :not_found
  end

  # --- Asking, approving (D2, N8) ---------------------------------------------

  test "asking to borrow: the form previews nothing pre-filled; a request waits for approval" do
    sign_in_with_household(@tendai, @household)
    get new_loan_path
    assert_response :success
    assert_select "input#loan_rate[value]", false, "L-5: no pre-filled rate"
    assert_select "details.add-interest:not([open])"
    assert_select "button", text: "Ask to borrow"

    post loans_path, params: { loan: { kind: "personal", amount: "2000", months: "12", rate: "10", purpose: "Phone",
      start_on: Loans::Schedule.default_start_on(@household).iso8601 } }
    loan = @household.loans.last
    assert_redirected_to loan_path(loan)
    assert loan.pending?
    assert_equal [ 200_000, 1_000, 220_000 ], [ loan.principal_cents, loan.rate_bps, loan.total_cents ]
    follow_redirect!
    assert_select ".flash", text: /Nothing leaves the piggy until another member approves/
    assert_select "#loan_approval", text: /Waiting for another member to approve/
    assert_select "#loan_approval button", text: "Cancel the request"
    assert_select "#loan_approval button", text: "Approve and pay out", count: 0
  end

  test "a refused request re-renders the form with the reason" do
    sign_in_with_household(@tendai, @household)
    post loans_path, params: { loan: { kind: "personal", amount: "9000", months: "12", purpose: "Car" } }
    assert_response :unprocessable_entity
    assert_select ".err", text: "The piggy has $2,500.00 in cash. You can borrow up to $2,500.00."
    assert_select "#loan_amount[value=?]", "9000"
  end

  RATE_WARNING = "That's about {apr} a year. Zimbabwe's law limits interest on any loan, even between family, " \
    "to 5% a year at present. Interest above that can't be enforced, and the borrower can claim back what was " \
    "paid above it for two years. You can still go ahead: the rate is your household's own agreement. " \
    "Dura doesn't set or advise on rates."

  def warning(apr) = RATE_WARNING.sub("{apr}", apr)

  test "Legal P1-1/P1-2: a personal loan above 5% a year warns, word for word, but does not block" do
    loan = request!(10_000, months: 2, rate: "20") # APR 157%
    assert loan.pending?, "warn, never block"
    sign_in_with_household(@rudo, @household)
    get loan_path(loan)
    assert_select "#loan_approval button", text: "Approve and pay out"
    assert_select ".terms .kv", text: /Interest rate \(flat\)\s*20%, about 157% a year \(APR\)/
    assert_select ".terms p.rate-warn[role=note]", text: warning("157%")
    get loans_path
    assert_select "#loan_#{loan.id} p.rate-warn[role=note]", text: warning("157%")
  end

  test "Legal P1-1: the boundary is the APR before rounding: 5.00% is quiet, 5.01% and 5.4% warn" do
    quiet = request!(12_000, months: 1, rate: "0.42")  # 50c on $120.00 over a month: exactly 5.00%
    just_over = request!(11_976, months: 1, rate: "0.42") # 50c on $119.76: 5.01%
    rounded = request!(10_000, months: 1, rate: "0.45") # 45c on $100.00: 5.4%, shown as about 5%
    sign_in_with_household(@rudo, @household)
    get loan_path(quiet)
    assert_select ".terms .kv", text: /0.42%, about 5% a year \(APR\)/
    assert_select ".rate-warn", false
    get loan_path(just_over)
    assert_select ".terms .rate-warn", text: warning("5%")
    get loan_path(rounded)
    assert_select ".terms .kv", text: /0.45%, about 5% a year \(APR\)/
    assert_select ".terms .rate-warn", text: warning("5%")
  end

  test "Legal P1-3: a joint loan shows the APR line with no warning: approval, loan page and list card" do
    loan = request!(10_000, user: @rudo, kind: :joint, months: 2, rate: "20", destination_envelope_id: @groceries.id)
    sign_in_with_household(@tendai, @household)
    get loan_path(loan)
    assert_select "#loan_approval button", text: "Approve and pay out"
    assert_select ".terms .kv", text: /Interest rate \(flat\)\s*20%, about 157% a year \(APR\)/
    assert_select ".rate-warn", false
    get loans_path
    assert_select "#loan_#{loan.id} .kv", text: /20%, about 157% a year \(APR\)/
    assert_select ".rate-warn", false
    approved!(loan, by: @tendai)
    get loan_path(loan)
    assert_select ".terms .kv", text: /20%, about 157% a year \(APR\)/
    assert_select ".rate-warn", false
  end

  test "the approver sees the request on the table, can dismiss it, and approves from the loan page" do
    loan = request!
    sign_in_with_household(@rudo, @household)
    get root_path
    assert_select "#loan-notice", text: /Tendai asks to borrow \$2,000\.00 from the piggy/
    assert_select "#loan-notice a.review[href=?]", loan_path(loan), text: "Review the request"

    delete loan_notice_path
    get root_path
    assert_select "#loan-notice", false

    get loan_path(loan)
    assert_select "#loan_approval h2", text: "Tendai asks to borrow $2,000.00 from the piggy"
    post approve_loan_path(loan), params: { note: "Fine by me" }
    assert_redirected_to loan_path(loan)
    assert loan.reload.open?
    assert_equal 50_000, @piggy.reload.balance_cents
    follow_redirect!
    assert_select ".flash", text: "Approved. $2,000.00 left the piggy."
    assert_select ".history", text: /Rudo approved/
    assert_select ".history", text: /Fine by me/
    assert_select ".schedule tbody tr", 12
  end

  test "the requester can't approve their own request; the approver can't cancel it" do
    loan = request!
    sign_in_with_household(@tendai, @household)
    post approve_loan_path(loan)
    follow_redirect!
    assert_select ".flash.alert", text: "You asked for this loan, so another member approves it."
    assert loan.reload.pending?

    sign_in_with_household(@rudo, @household)
    post cancel_loan_path(loan)
    follow_redirect!
    assert_select ".flash.alert", text: "Only Tendai can cancel this request."
    post decline_loan_path(loan), params: { note: "Not this month" }
    assert_equal "declined", loan.reload.status
  end

  # --- Cash-in repayment rows (N3, R6) ----------------------------------------

  test "a household cash-in shows the joint loan's due instalment first and records the repayment" do
    loan = back_then(SEPT) do
      approved!(request!(8_000, user: @rudo, kind: :joint, months: 2, rate: "0", destination_envelope_id: @groceries.id), by: @tendai)
    end
    sign_in_with_household(@rudo, @household)
    get new_cash_in_path
    assert_select ".split.repay .nm .ln", text: "Repay piggy · Date night"
    assert_select ".split.repay .need", text: "owes $40.00 · behind"
    assert_select ".split.repay > .money-field:last-child #repay_#{loan.id}", 1, "the x sits before the input, so inputs line up"
    assert_select ".split.repay input[data-need='4000'][data-repay=true]"
    first_split = css_select(".split input").first
    assert_equal "repay_#{loan.id}", first_split["id"], "repayment rows come before the envelopes"

    before = balances(@household)
    post cash_ins_path, params: { cash_in: { funding_source_id: @household.funding_sources.first.id, electronic: "100",
      splits: { @groceries.id => "60" }, repayments: { loan.id => "40" } } }
    assert_redirected_to root_path
    assert_equal before["Piggy bank"] + 4_000, @piggy.reload.balance_cents
    assert_equal before["Groceries"] + 6_000, @groceries.reload.balance_cents
    assert_equal 4_000, loan.reload.paid_cents
    assert_ledger_consistent(@household)
  end

  test "a refused repayment rolls the whole cash-in back" do
    loan = back_then(SEPT) do
      approved!(request!(8_000, user: @rudo, kind: :joint, months: 2, rate: "0", destination_envelope_id: @groceries.id), by: @tendai)
    end
    sign_in_with_household(@rudo, @household)
    entries = @household.entries.count
    post cash_ins_path, params: { cash_in: { funding_source_id: @household.funding_sources.first.id, electronic: "100",
      repayments: { loan.id => "100" } } }
    assert_response :unprocessable_entity
    assert_select ".err", text: "Only $80.00 is left to repay."
    assert_equal entries, @household.entries.count
  end

  test "the borrower's pocket cash-in shows the personal loan row; the household sees the repayment, not the pocket" do
    loan = back_then(SEPT) { approved!(request!(200_000)) }
    sign_in_with_household(@tendai, @household)
    get pocket_path
    get new_cash_in_path
    assert_select ".split.repay .ln", text: "Repay piggy · Phone"
    assert_select ".split.repay .need", text: "owes $183.33 · behind"

    spending = env(pocket, "Spending")
    post cash_ins_path, params: { cash_in: { funding_source_id: pocket.funding_sources.first.id, electronic: "300",
      splits: { spending.id => "116.67" }, repayments: { loan.id => "183.33" } } }
    assert_redirected_to root_path
    assert_equal 18_333, loan.reload.paid_cents
    assert_equal 50_000 + 18_333, @piggy.reload.balance_cents
    assert_ledger_consistent(@household)
    assert_ledger_consistent(pocket)

    sign_in_with_household(@rudo, @household)
    get new_cash_in_path
    assert_select ".split.repay", false, "personal loans are repaid from the pocket, not the household cash-in"
    get loan_path(loan)
    assert_select ".history", text: /Tendai repaid \$183.33 — Phone, 1 of 12/
    assert_select "body", text: /Spending/, count: 0
    assert_select "a[href=?]", new_loan_repayment_path(loan), false
    assert_select "a[href=?]", new_loan_forgiveness_path(loan)
  end

  # --- Forms on an open loan --------------------------------------------------

  test "repay, new plan, skip and forgive from the loan page; a closed loan shows the interest" do
    loan = approved!(request!(10_000, months: 2, rate: "10"))
    sign_in_with_household(@tendai, @household)
    get new_loan_repayment_path(loan)
    assert_select "select#repayment_from_envelope_id option", text: "Spending"
    post loan_repayments_path(loan), params: { repayment: { amount: "55", from_envelope_id: env(pocket, "Spending").id } }
    assert_redirected_to loan_path(loan)
    assert_equal 5_500, loan.reload.paid_cents

    post skip_loan_path(loan)
    follow_redirect!
    assert_select ".flash", text: /The plan ends a month later/
    post loan_reschedule_path(loan), params: { reschedule: { months: "1" } }
    follow_redirect!
    assert_select ".flash", text: "New plan saved. The total is the same: $110.00."

    get new_loan_forgiveness_path(loan)
    assert_redirected_to loan_path(loan), "the borrower is sent back, not shown a form that can only refuse"
    follow_redirect!
    assert_select ".flash.alert", text: "Only someone other than the borrower can forgive this loan."
    assert_select "a[href=?]", new_loan_forgiveness_path(loan), false
    post loan_forgiveness_path(loan), params: { forgiveness: { amount: "10" } }
    assert_response :unprocessable_entity
    assert_select ".err", text: "Only someone other than Tendai can forgive this loan."

    post loan_repayments_path(loan), params: { repayment: { amount: "55" } }
    follow_redirect!
    assert_select ".flash", text: "Repaid $55.00. That's the whole loan: it's closed."
    assert_select ".closed-line", text: "You paid yourselves $10.00 in interest instead of paying a lender."
    assert_select ".lpill.closed", text: "Paid off"
  end

  test "only the borrower can open the repay form of a personal loan" do
    loan = approved!(request!(10_000, months: 2))
    sign_in_with_household(@rudo, @household)
    get new_loan_repayment_path(loan)
    assert_redirected_to loan_path(loan)
    follow_redirect!
    assert_select ".flash.alert", text: "Only Tendai can repay this loan, from their pocket."

    post loan_forgiveness_path(loan), params: { forgiveness: { amount: "110", note: "Happy birthday" } }
    follow_redirect!
    assert_select ".flash", text: "Forgave $110.00. Nothing is left: the loan is closed."
    assert_select ".history", text: /Happy birthday/
  end

  # --- 2b: request form, plan states, per-viewer repay note (N21, N22) ----------

  test "the request form: the money input and a % affix, optional interest that can be removed, the cash limit, plan from next month start" do
    sign_in_with_household(@tendai, @household)
    get new_loan_path
    assert_select "form[data-loan-form-cash-value='250000']", 1, "the preview knows the piggy's cash"
    assert_select ".money-field .cur", text: "$"
    assert_select ".money-field #loan_amount"
    assert_select ".affix.post > span", text: "%"
    assert_select ".affix.post #loan_rate"
    assert_select "#loan_amount_over[hidden][role=alert]"
    assert_select "button[type=submit][data-loan-form-target=submit]", text: "Ask to borrow"
    assert_select "details.add-interest summary", text: "Add interest (optional)"
    assert_select "details.add-interest button[data-action='loan-form#removeInterest']", text: "No interest (0%)"
    assert_select ".preview [data-loan-form-target=paidRow][hidden]", 1, "shown only when it differs from Money lent"
    options = css_select("#loan_start_on option").map { it["value"] }
    assert_equal "2026-11-01", options.first, "N22: the first month start after today"
    assert_equal 13, options.size
    assert_not_includes options, this_month.iso8601
    assert_select "#loan_start_on option[selected]", text: "1 Nov 2026"
  end

  test "N22: a first payment before the next month start is refused with the reason" do
    sign_in_with_household(@tendai, @household)
    post loans_path, params: { loan: { kind: "personal", amount: "100", months: "2", start_on: this_month.iso8601 } }
    assert_response :unprocessable_entity
    assert_select ".err", text: "The first payment can be 1 Nov 2026 at the earliest, the first month start after today."
    assert_empty @household.loans
  end

  test "the plan says Paid, Behind, Next and Upcoming; the monthly line counts payments" do
    loan = back_then(SEPT) { approved!(request!(200_000)) } # due 1 Oct (behind), 1 Nov (next), ...
    Loans::Repay.call(loan: loan, user: @tendai, amount_cents: 10_000, from_envelope_id: env(pocket, "Spending").id)
    sign_in_with_household(@rudo, @household)
    get loan_path(loan)
    states = css_select(".schedule tbody tr td:last-child").map { it.text.strip }
    assert_equal [ "Behind · $100.00 paid", "Next" ] + [ "Upcoming" ] * 10, states
    assert_select ".schedule tr.behind", 1
    assert_select ".standing .loan-progress .behind", text: /Behind since\s*1 Oct 2026/
    assert_select ".standing .loan-progress", text: /Next due/, count: 0
    assert_select ".terms .kv", text: /Monthly\s*11 × \$183.33, then \$183.37/

    even = back_then(SEPT) { approved!(request!(40_000, months: 4, rate: "25")) }
    Loans::Repay.call(loan: even, user: @tendai, amount_cents: 12_500, from_envelope_id: env(pocket, "Spending").id)
    get loan_path(even)
    assert_select ".terms .kv", text: /Monthly\s*4 payments of \$125\.00/
    assert_select ".terms .kv", text: /25%, about 115% a year \(APR\)/
    assert_select ".standing .loan-progress", text: /Next due\s*1 Nov 2026/
    assert_select ".standing .loan-progress", text: /Behind since/, count: 0
    assert_equal [ "Paid", "Next", "Upcoming", "Upcoming" ], css_select(".schedule tbody tr td:last-child").map { it.text.strip }
  end

  test "the repay note is per viewer; a joint loan keeps Repay for every member" do
    loan = approved!(request!(10_000, months: 2))
    sign_in_with_household(@tendai, @household)
    get loan_path(loan)
    assert_select "a[href=?]", new_loan_repayment_path(loan), text: "Repay"
    assert_select ".standing p.small", text: /repays from their pocket/, count: 0

    sign_in_with_household(@rudo, @household)
    get loan_path(loan)
    assert_select "a[href=?]", new_loan_repayment_path(loan), false
    assert_select ".standing p.small", text: "Tendai repays from their pocket. You see the repayments, never the pocket."

    joint = approved!(request!(8_000, user: @rudo, kind: :joint, months: 2, rate: "0", destination_envelope_id: @groceries.id), by: @tendai)
    [ @rudo, @tendai ].each do |member|
      sign_in_with_household(member, @household)
      get loan_path(joint)
      assert_select "a[href=?]", new_loan_repayment_path(joint), text: "Repay"
      assert_select ".standing p.small", text: /repays from their pocket/, count: 0
    end
  end
end
