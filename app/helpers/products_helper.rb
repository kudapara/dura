module ProductsHelper
  # "every 7 days", "about every 4 weeks", "about monthly".
  def gap_words(days)
    return "Not enough purchases yet" if days.nil?
    case days
    when 1 then "Daily"
    when 2..10 then "Every #{days} days"
    when 11..24 then "About every #{(days / 7.0).round} weeks"
    when 25..35 then "About monthly"
    else "About every #{(days / 30.0).round} months"
    end
  end

  def due_words(date, today = Current.household.today)
    days = (date - today).to_i
    if days < -1 then "#{-days} days overdue"
    elsif days == -1 then "Due yesterday"
    elsif days.zero? then "Due today"
    elsif days == 1 then "Due tomorrow"
    else "Due in #{days} days"
    end
  end

  def quantity_words(line)
    [ ("#{line.quantity.to_s("F").sub(/\.0\z/, "")} ×" if line.quantity && line.quantity != 1), line.size ].compact.join(" ")
  end

  def percent_words(fraction) = "#{(fraction * 100).round}%"

  # The three pages of "What we buy", as one segmented control.
  def buying_tabs(current)
    tabs = { "index" => [ "Everything", products_path ], "due" => [ "Due soon", due_products_path ], "cuts" => [ "Where to cut", cuts_products_path ] }
    tag.nav(class: "seg full buying-tabs", aria: { label: "What we buy" }) do
      safe_join(tabs.map { |key, (label, path)| link_to(label, path, aria: { current: ("page" if key == current) }) })
    end
  end

  # "Itemised: 62% of $412 spent". Advice rests on this share, so say it.
  def coverage_note(coverage)
    return if coverage.nil? || coverage.share.nil?
    tag.p(class: "small coverage", id: "coverage") do
      safe_join([ tag.b(percent_words(coverage.share)), " of the ", money(coverage.spent_cents),
        " spent in this time is listed item by item. The rest has no items, so it isn't counted here." ])
    end
  end
end
