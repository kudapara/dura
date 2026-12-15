module ApplicationHelper
  # currency: the amount's currency code when it isn't the household's (an
  # envelope, bill or posting in another currency, multi-currency D8).
  def money(cents, household = Current.household, currency: nil)
    return household.format_money(cents, currency) if household
    currency ? Money::Currency.fetch(currency).format(cents) : Money.format(cents)
  end

  # A hero amount: the cents are set smaller and quieter (BRAND.md, Type).
  # "$1,284.50" -> <span class="whole">$1,284</span><span class="cents">.50</span>
  def hero_money(cents, household = Current.household, currency: nil)
    text = money(cents, household, currency: currency)
    if (m = text.match(/\A(.*\d)([.,]\d{2})(\D*)\z/))
      tag.span(m[1], class: "whole") + tag.span(m[2] + m[3], class: "cents")
    else
      tag.span(text, class: "whole")
    end
  end

  # The sheet (a native <dialog>, see sheet_controller.js) when loaded into the
  # "sheet" frame; a plain page otherwise (direct visits, no-JS, system tests
  # that open URLs directly). The title names the dialog (#sheet-title).
  # back: [label, path] for the plain-page version; without it the back link
  #   goes one level up the navigation (NavigationHelper#back_link).
  # variant: on desktop a sheet is a right-hand drawer; :dialog makes it a
  #   centred dialog, for confirmations and short choices.
  def sheet(title: nil, back: nil, variant: nil, &block)
    body = capture(&block)
    if turbo_frame_request?
      turbo_frame_tag("sheet") do
        head = tag.div(class: "sheet-head", data: { sheet_variant: variant&.to_s }) do
          tag.span(class: "grab", aria: { hidden: true }, data: { action: "pointerdown->sheet#dragStart" }) +
            (title ? tag.h2(title, id: "sheet-title") : tag.h2(content_for(:sheet_title) || "Dura", id: "sheet-title", class: "sr-only")) +
            tag.button(icon("x"), type: "button", class: "x", aria: { label: "Close" }, data: { action: "sheet#close" })
        end
        head + body
      end
    else
      tag.div(class: "wrap page sheet-page") do
        back_link(*Array(back)) + (title ? tag.h1(title) : "".html_safe) + body
      end
    end
  end

  def sheet_link(name = nil, url = nil, **options, &block)
    options[:data] = (options[:data] || {}).merge(turbo_frame: "sheet")
    block ? link_to(name, options, &block) : link_to(name, url, **options)
  end

  # currency: offer only envelopes in that currency; the others are rendered
  # hidden and disabled, so a script can offer them when the currency changes
  # (the spend sheet's chips).
  def envelope_options(envelopes, selected: nil, snapshot: nil, household: Current.household, currency: nil)
    safe_join(envelopes.map do |e|
      label = e.label
      label += " (#{household.format_money(e.balance_cents, e.currency_code)})" if snapshot
      other = currency.present? && e.currency_code != currency
      tag.option(label, value: e.id, selected: !other && e.id.to_s == selected.to_s, hidden: other, disabled: other,
        data: { name: e.name, balance: e.balance_cents, currency: e.currency_code, symbol: household.symbol_for(e.currency_code) })
    end)
  end

  # The one money field (styleguide "Money input"): the currency symbol stays
  # in view as a fixed prefix, figures are tabular, thousands are grouped as
  # you type (money_input_controller.js), the keyboard is the decimal pad.
  #   size:  :sm (split rows), :md (forms), :lg (a sheet's main amount; the
  #          default when the field has autofocus), :hero (the spend sheet).
  #   error: a message from the server, shown under the field and announced.
  # The prefix is aria-hidden: the field's label names the amount.
  #   currency: the symbol to show, when it isn't the household's (a mukando
  #          group keeps its own currency).
  def money_input(name, value = nil, size: nil, error: nil, currency: nil, **options)
    household = Current.household
    id = options[:id] || sanitize_to_id(name)
    size ||= options[:autofocus] ? :lg : :md
    extra = options.delete(:class).to_s.split - %w[inp money]
    data = (options.delete(:data) || {}).dup
    data[:money_input_target] = "input"
    data[:action] = [ data[:action], "input->money-input#format beforeinput->money-input#guard blur->money-input#tidy" ].compact.join(" ")
    aria = (options.delete(:aria) || {}).dup
    if error.present?
      aria[:invalid] = true
      aria[:describedby] = [ aria[:describedby], "#{id}_error" ].compact.join(" ")
    end
    input = text_field_tag(name, value, {
      id: id, class: [ "inp", "money", *extra ].join(" "), inputmode: "decimal", enterkeyhint: "done",
      autocomplete: "off", autocorrect: "off", spellcheck: false, placeholder: "0.00", maxlength: 16,
      data: data, aria: aria
    }.merge(options))
    field = tag.span(class: [ "money-field", "money-#{size}" ], data: { controller: "money-input" }) do
      tag.span(currency || household&.currency_symbol || "$", class: "cur", aria: { hidden: true }) + input
    end
    field + (error.present? ? tag.p(error, id: "#{id}_error", class: "field-err", role: "alert") : "".html_safe)
  end

  # Per-currency amounts side by side, never added (D8): "$120.00 · ZiG3,400.00".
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
