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

  def bill_plan_line(bill)
    parts = [ bill_repeat_label(bill.repeat) ]
    parts << "from #{bill.envelope.label}" if bill.envelope
    parts.join(" · ")
  end
end
