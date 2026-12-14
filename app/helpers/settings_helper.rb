# Settings index and its controls. The index is groups of rows (icon, label,
# current value, chevron); each row opens one page. settings_rows is the single
# list both the phone index and the desktop left pane are drawn from.
module SettingsHelper
  Row = Data.define(:key, :label, :icon, :value, :path, :tone)

  def settings_page_path(section, **options)
    section.to_s == "account" ? account_path(**options) : settings_section_path(section, **options)
  end

  # Groups of rows, in order. Most personal first, danger last.
  def settings_groups(user = Current.user, household = Current.household, membership = current_membership)
    pocket = household.pocket?
    [
      [ nil, [
        Row.new("appearance", "Appearance", "palette",
          "#{User::ACCENTS.fetch(user.accent)} · #{user.appearance.capitalize}", settings_section_path("appearance"), nil)
      ] ],
      [ nil, [
        Row.new("household", pocket ? "Pocket" : "Household", "house",
          pocket ? "#{household.currency_symbol} · month from the #{household.month_start_day.ordinalize}" : household.name,
          settings_section_path("household"), nil),
        Row.new("notifications", "Notifications", "bell", notifications_summary(user), settings_section_path("notifications"), nil),
        Row.new("calendar", "Calendar feed", "calendar-blank",
          membership.calendar_feed_active? ? (membership.calendar_show_amounts ? "On · with amounts" : "On") : "Off",
          settings_section_path("calendar"), nil)
      ] ],
      [ nil, [
        Row.new("privacy", "Privacy and AI", "shield-check", user.ai_consent? ? "AI on" : "AI off", settings_section_path("privacy"), nil),
        Row.new("install", "Install Dura", "device-mobile", nil, settings_section_path("install"), nil),
        Row.new("help", "Help", "lifebuoy", "Guides, tour", settings_section_path("help"), nil)
      ] ],
      [ nil, [
        Row.new("danger", "Danger zone", "warning-octagon", nil, settings_section_path("danger"), :neg)
      ] ]
    ]
  end

  TITLES = {
    "appearance" => "Appearance", "household" => "Household", "notifications" => "Notifications",
    "calendar" => "Calendar feed", "account" => "Account", "privacy" => "Privacy and AI",
    "install" => "Install Dura", "help" => "Help", "danger" => "Danger zone"
  }.freeze

  # "Africa/Harare" -> "Harare"
  def zone_label(household) = household.time_zone.to_s.split("/").last.to_s.tr("_", " ")

  def settings_title(section) = TITLES.fetch(section.to_s)

  def notifications_summary(user)
    on = []
    on << "Bills" if user.bill_reminders_subscribed?
    on << "weekly email" if user.digest_subscribed?
    on << "news" if user.news_subscribed?
    on.any? ? on.join(", ").upcase_first : "All off"
  end

  # A labelled switch that saves on change and states its state ("On"/"Off").
  # The hidden "0" makes an unticked box send a value; the last value wins.
  # Without JavaScript a Save button appears and the page reloads.
  #
  #   settings_switch id: "weekly-email", url: digest_subscription_path, param: :subscribed,
  #     checked: user.digest_subscribed?, label: "Weekly email", hint: "Every Monday."
  def settings_switch(id:, url:, param:, checked:, label:, hint: nil, method: :patch, disabled: false, extra: nil)
    form_with url: url, method: method, id: id, class: "set-switch",
      data: { controller: "autosubmit", action: "change->autosubmit#submit" } do
      row = tag.label(class: "switch-row", for: "#{id}-input") do
        tag.span(class: "bd") do
          tag.span(label, class: "t") + (hint ? tag.span(hint, class: "d") : "".html_safe)
        end +
          tag.span(class: "switch-state", aria: { hidden: true }) +
          hidden_field_tag(param, "0", id: nil) +
          check_box_tag(param, "1", checked, id: "#{id}-input", class: "switch", role: "switch", disabled: disabled,
            aria: { describedby: "#{id}-status" })
      end
      row + (extra || "".html_safe) +
        tag.p("", class: "status-line", id: "#{id}-status", role: "status") +
        tag.noscript(tag.button("Save", type: "submit", class: "btn sm"))
    end
  end

  # The page head inside the settings pane: a back link to the index on
  # phones (hidden from 1100 px, where the index is beside it), then the title.
  # /settings itself is the index: no back link there.
  def settings_page_head(title, lead = nil)
    tag.header(class: "set-head") do
      (@section ? link_to(safe_join([ icon("arrow-left"), "Settings" ]), settings_path, class: "back set-back") : "".html_safe) +
        tag.h1(title, id: "settings-page-title") +
        (lead ? tag.p(lead, class: "hint") : "".html_safe)
    end
  end
end
