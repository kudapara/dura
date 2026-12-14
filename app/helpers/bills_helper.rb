# Bills: a plan, not money. These only turn a due date's state into words.
module BillsHelper
  REPEAT_LABELS = { "none" => "Once", "weekly" => "Every week", "monthly" => "Every month", "yearly" => "Every year" }.freeze

  def bill_repeat_label(repeat) = REPEAT_LABELS.fetch(repeat.to_s, repeat.to_s)

  # One pill per state. Overdue is a state of an unpaid occurrence, not a
  # stored one, so it is decided by the date.
  def bill_state_pill(occurrence)
    css, label = case occurrence.state
    when "paid" then [ "paid", "Paid" ]
    when "part_paid" then [ "part", "Part paid" ]
    when "skipped" then [ "skipped", "Skipped" ]
    else occurrence.overdue? ? [ "overdue", "Overdue" ] : [ "open", "Due" ]
    end
    tag.span(label, class: "lpill #{css}")
  end

  # "Everyone, equal shares" / "Sam" / "Alex and Sam, equal shares" /
  # "Alex $40.00 · Sam $60.00".
  def bill_whose_line(bill, members)
    ids = members.map(&:id)
    responsible = bill.responsible_user_ids(ids)
    names = responsible.map { |id| members.find { it.id == id }&.display_name }.compact
    return "Everyone, equal shares" if bill.everyone? || responsible == ids && bill.split != "custom"
    return names.first if names.size == 1
    if bill.split == "custom"
      bill.shares_for(bill.amount_cents, ids).map { |id, cents| "#{members.find { it.id == id }&.display_name} #{money(cents, currency: bill.currency_code)}" }.join(" · ")
    else
      "#{names.to_sentence}, equal shares"
    end
  end

  def bill_plan_line(bill)
    parts = [ bill_repeat_label(bill.repeat) ]
    parts << "from #{bill.envelope.label}" if bill.envelope
    parts.join(" · ")
  end
end
