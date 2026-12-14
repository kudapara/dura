require "application_system_test_case"

# F4 (a pool loan and a handover) and F5 (the share-out) in a phone-sized
# browser (tmp/BRIEF.md S3, M7, M8, M19; Legal C-1). The months themselves
# are recorded through the services (F3 has its own system test); what the
# keeper and the members do here goes through the screens.
class MukandoLoanAndShareOutTest < ApplicationSystemTestCase
  P2_TAIL = "Zimbabwe's law limits interest on any loan, including in a savings group, to 5% a year at present."

  setup do
    travel_to Time.zone.local(2026, 11, 10, 12)
    @group, users = mukando_group!(%w[Chipo Tsitsi Rudo])
    @chipo, @tsitsi, @rudo = users.values_at("Chipo", "Tsitsi", "Rudo")
    # Tsitsi month 1 (5 Nov), Chipo month 2, Rudo month 3 (5 Jan 2027); $100.00 + $20.00 savings, 10% charge.
    @cycle = start_cycle!(@group, @chipo, order: [ @tsitsi, @chipo, @rudo ].map { mem(@group, it).id })
    @rudo_cash = location!(@group, @chipo, @rudo, "Rudo cash")
    @ecocash = location!(@group, @chipo, @tsitsi, "Tsitsi — EcoCash", kind: "account")
    pay_month!(0, @rudo_cash)
  end

  teardown { travel_back }

  def pay_month!(index, location)
    [ @chipo, @tsitsi, @rudo ].each do |u|
      entry = contribute!(@group, @chipo, u, index, location)
      confirm!(entry, u) if entry.pending?
    end
  end

  test "F4: the keeper records a loan from a named place, the borrower confirms; a handover both custodians confirm" do
    using_session(:chipo) do
      sign_in_through_ui @chipo
      visit mukando_group_path(@group)
      click_on "Record"
      within("#sheet") do
        click_on "A loan from the pool"
        assert_selector "#mk-lendable", text: "The pool can lend $60.00"
        select "Rudo", from: "Who borrowed?"
        assert_selector "#mk-explain", text: "Rudo will be asked to confirm it."
        fill_in "How much?", with: "60"
        select "Rudo cash (cash, held by Rudo)", from: "From where?"
        assert_selector "label", text: "When was the money lent?"
        assert_selector ".mk-date-echo", text: "10 Nov 2026"
        click_on "Check the loan"
      end
      assert_selector "#mk-loan-check", text: "Check the loan to Rudo"
      assert_selector ".disclosure .kv", text: /Money lent\s*\$60\.00/
      assert_selector ".disclosure .kv", text: /Amount paid to borrower\s*\$60\.00/
      assert_selector ".mk-loan-warn", text: /That's about \d+% a year: \$6\.00 on \$60\.00, repaid by 5 Jan 2027\. #{Regexp.escape(P2_TAIL)}/
      click_on "Record the loan"
      assert_text "Recorded the $60.00 loan to Rudo. It counts once Rudo confirms it."
      assert_selector "h1", text: "Loan to Rudo"
      assert_selector ".mk-pill", text: "Waiting for Rudo to confirm"
    end

    using_session(:rudo) do
      sign_in_through_ui @rudo
      visit mukando_group_path(@group)
      within("#mk-waiting .mk-confirm", text: "Loan to Rudo") do
        assert_selector ".mk-loan-warn", text: P2_TAIL
        click_on "Yes, that's right"
      end
      assert_text "Confirmed: Loan to Rudo."
      assert_selector "#mk-position .kv", text: /Left on my loan\s*\$66\.00/
    end

    # The rest of the cash moves from Rudo to Tsitsi's EcoCash: both confirm.
    using_session(:chipo) do
      visit mukando_group_path(@group)
      assert_selector "#mk-loans .mk-row-link", text: /Rudo · \$60\.00/
      click_on "Record"
      within("#sheet") do
        click_on "Money changed hands"
        select "Rudo cash (cash, held by Rudo)", from: "From"
        select "Tsitsi — EcoCash (account, held by Tsitsi)", from: "To"
        fill_in "How much?", with: "300"
        assert_selector "label", text: "When was it handed over?"
        click_on "Record it"
      end
      assert_text "Recorded the $300.00 handover from Rudo cash to Tsitsi — EcoCash. Both places change once Rudo and Tsitsi confirm."
      assert_selector "#mk-pool .kv", text: /Rudo cash.*\$300\.00\s*−\$300\.00 waiting/m
      assert_selector "#mk-pool .kv.total", text: "$300.00"
    end

    [ [ :rudo, @rudo ], [ :tsitsi, @tsitsi ] ].each do |name, user|
      using_session(name) do
        sign_in_through_ui user if name == :tsitsi
        visit mukando_confirmations_path
        within(".mk-confirm", text: "Handover from Rudo cash to Tsitsi — EcoCash") { click_on "Yes, that's right" }
        assert_text "Confirmed: Handover from Rudo cash to Tsitsi — EcoCash."
      end
    end

    using_session(:chipo) do
      visit mukando_group_locations_path(@group)
      assert_selector "##{ActionView::RecordIdentifier.dom_id(@rudo_cash)} .kv", text: /Rudo cash.*\$0\.00/m
      assert_selector "##{ActionView::RecordIdentifier.dom_id(@ecocash)} .kv", text: /Tsitsi — EcoCash.*\$300\.00/m
      assert_no_text "waiting"
      assert_selector ".kv.total", text: "$300.00"
    end
  end

  test "F5: the share-out, a write-off the members who bear it agree to, finalising, and each member confirming what she received" do
    loan = Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, @rudo).id, principal_cents: 6_000, location_id: @rudo_cash.id)
    confirm!(loan.disbursement, @rudo)
    confirm!(Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @rudo_cash.id), @tsitsi)
    travel_to Time.zone.local(2026, 12, 5, 12)
    pay_month!(1, @rudo_cash)
    Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 1, location_id: @rudo_cash.id)
    travel_to Time.zone.local(2027, 1, 5, 12)
    pay_month!(2, @rudo_cash)
    confirm!(Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 2, location_id: @rudo_cash.id), @rudo)

    using_session(:chipo) do
      sign_in_through_ui @chipo
      visit mukando_group_path(@group)
      within("#mk-share-ready") { click_on "See the share-out" }
      assert_selector "h1", text: "Share-out"
      assert_selector "#mk-line-#{mem(@group, @rudo).id} summary", text: "Still owes $4.00"
      assert_selector "#mk-owing h2", text: "Rudo still owes $4.00"
      assert_selector "#mk-owing li", text: "She pays it."
      assert_selector "#mk-owing li", text: "The group lets it go."
      assert_button "Finalise the share-out", disabled: true
      # M21 #3: on the ready screen every breakdown is open already.
      assert_selector "#mk-line-#{mem(@group, @chipo).id} .mk-breakdown .kv", text: /Share of the loan charges\s*\+\$2\.00/
      fill_in "Note for the group (optional)", with: "Agreed at our meeting"
      click_on "Ask the group to write off $4.00 for Rudo"
      assert_text "Recorded the write-off of $4.00 for Rudo. It counts once Tsitsi agrees."
      assert_selector "#mk-write-offs-waiting", text: "Waiting for Tsitsi"
      assert_selector "#mk-line-#{mem(@group, @rudo).id} summary", text: "Still owes $4.00"
    end

    using_session(:tsitsi) do
      sign_in_through_ui @tsitsi
      visit mukando_group_path(@group)
      within("#mk-waiting .mk-confirm", text: "Write-off of what Rudo still owes") do
        assert_selector ".mk-write-off-explain", text: "Yours would go from $62.00 to $60.00."
        assert_selector ".mk-effect .kv", text: /Rudo\s*owes \$4\.00 → \$0\.00/
        assert_text "Agreed at our meeting"
        click_on "I agree"
      end
      assert_text "Confirmed: Write-off of what Rudo still owed."
    end

    using_session(:chipo) do
      visit mukando_group_share_out_path(@group)
      assert_selector "#mk-line-#{mem(@group, @rudo).id} summary", text: "$0.00"
      assert_selector "#mk-line-#{mem(@group, @tsitsi).id} summary", text: "$60.00"
      accept_confirm_dialog { click_on "Finalise the share-out" }
      assert_text "The share-out is final and the cycle has closed. Each member now confirms what she received."
      assert_selector "#mk-line-#{mem(@group, @tsitsi).id} .mk-pill", text: "Waiting for confirmation"
    end

    using_session(:tsitsi) do
      visit mukando_confirmations_path
      within(".mk-confirm", text: "Share-out to Tsitsi") do
        assert_text "Your share-out from the cycle. Saying yes confirms you received it."
        click_on "Yes, that's right"
      end
      assert_text "Confirmed: Share-out to Tsitsi."
      visit mukando_group_share_out_path(@group)
      assert_selector "#mk-line-#{mem(@group, @tsitsi).id} .mk-pill", text: "Received"
    end
    assert @cycle.reload.closed?
    assert_equal 0, @group.book.pool_total_cents
  end
end
