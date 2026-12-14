module ApplicationHelper
  def money(cents, household = Current.household)
    household ? household.format_money(cents) : Money.format(cents)
  end

  # Bottom sheet when loaded into the "sheet" frame; a plain page otherwise
  # (direct visits, no-JS, system tests that open URLs directly).
  # back: where the plain-page version links back to (mukando has no table).
  def sheet(title: nil, back: [ "Back to the table", root_path ], &block)
    body = capture(&block)
    if turbo_frame_request?
      turbo_frame_tag("sheet") do
        tag.div(class: "grab") +
          tag.button(icon("x"), type: "button", class: "x", aria: { label: "Close" }, data: { action: "sheet#close" }) +
          (title ? tag.h2(title) : "".html_safe) + body
      end
    else
      tag.div(class: "wrap page") do
        back_link(*back) + (title ? tag.h1(title) : "".html_safe) + body
      end
    end
  end

  def back_link(text, path)
    link_to(safe_join([ icon("arrow-left"), text ]), path, class: "back")
  end

  def sheet_link(name = nil, url = nil, **options, &block)
    options[:data] = (options[:data] || {}).merge(turbo_frame: "sheet")
    block ? link_to(name, options, &block) : link_to(name, url, **options)
  end

  # Prototype billsHTML: a little stack of notes sized by the amount.
  def bills(cents, symbol:, big: false)
    amount = cents.to_i / 100.0
    count = amount <= 0 ? 0 : [ big ? 6 : 4, [ 1, Math.log2(amount / 5 + 1).ceil ].max ].min
    denom = if amount >= 100 then "100" elsif amount >= 50 then "50" elsif amount >= 20 then "20" elsif amount >= 10 then "10" else "5" end
    safe_join(Array.new(count) do |i|
      tag.div(tag.span("#{symbol}#{denom}"), class: "bill", style: "top:#{i * 5}%;transform:rotate(#{(i.odd? ? 1 : -1) * (i * 1.6)}deg)")
    end)
  end

  def envelope_options(envelopes, selected: nil, snapshot: nil, household: Current.household)
    safe_join(envelopes.map do |e|
      label = e.label
      label += " (#{household.format_money(e.balance_cents, e.currency_code)})" if snapshot
      tag.option(label, value: e.id, selected: e.id.to_s == selected.to_s,
        data: { name: e.name, balance: e.balance_cents })
    end)
  end

  def money_input(form_or_name, value = nil, **options)
    options = { class: "inp money", inputmode: "decimal", autocomplete: "off", placeholder: "#{Current.household&.currency_symbol || "$"}0" }.merge(options)
    text_field_tag(form_or_name, value, **options)
  end

  # Per-currency amounts side by side, never added (D8): "$120 · ZiG3,400".
  # Zero lines are left out unless everything is zero.
  def currency_amounts(amounts, household = Current.household, joiner: " · ")
    shown = amounts.reject { |_, cents| cents.to_i.zero? }
    shown = amounts.first(1).to_h if shown.empty?
    shown.map { |code, cents| household.format_money(cents, code) }.join(joiner)
  end

  # { code => cash } for some envelopes, home first; just home when empty.
  def cash_by_currency(envelopes, household = Current.household)
    sums = envelopes.group_by(&:currency_code).transform_values { |es| es.sum(&:balance_cents) }
    sums = { household.currency_code => 0 }.merge(sums) if sums.empty? || sums.key?(household.currency_code)
    sums.sort_by { |code, _| code == household.currency_code ? "" : code }.to_h
  end

  def flash_messages
    safe_join(flash.to_h.slice("notice", "alert").map do |type, message|
      tag.div(message, class: "flash #{type == "alert" ? "alert" : ""}", role: type == "alert" ? "alert" : "status")
    end)
  end

  def form_error(message)
    tag.p(message, class: "err", role: "alert") if message.present?
  end

  def entry_date(entry, household = Current.household)
    l(entry.occurred_at.in_time_zone(household.zone).to_date, format: :short)
  end
end
