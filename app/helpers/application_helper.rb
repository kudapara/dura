module ApplicationHelper
  def money(cents, household = Current.household)
    household ? household.format_money(cents) : Money.format(cents)
  end

  # A hero amount: the cents are set smaller and quieter (BRAND.md, Type).
  # "$1,284.50" -> <span class="whole">$1,284</span><span class="cents">.50</span>
  def hero_money(cents, household = Current.household)
    text = money(cents, household)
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

  def envelope_options(envelopes, selected: nil, snapshot: nil, household: Current.household)
    safe_join(envelopes.map do |e|
      label = e.label
      label += " (#{household.format_money(e.balance_cents)})" if snapshot
      tag.option(label, value: e.id, selected: e.id.to_s == selected.to_s,
        data: { name: e.name, balance: e.balance_cents })
    end)
  end

  def money_input(form_or_name, value = nil, **options)
    options = { class: "inp money", inputmode: "decimal", autocomplete: "off", placeholder: "#{Current.household&.currency_symbol || "$"}0" }.merge(options)
    text_field_tag(form_or_name, value, **options)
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
