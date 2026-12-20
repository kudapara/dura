# The app's navigation model: one list of destinations drawn three ways (the
# phone tab bar, the desktop rail, the Plan and Money hubs) and the default
# for every back link.
#
#   Table   the envelopes (home), the savings pot, IOUs, arranging
#   Plan    what is coming: bills, expected income, shopping, debt, the coach
#   Spend   the daily act, in the middle of the tab bar (#nav-spend)
#   Money   what happened: activity, the month, loans, the pot, investments, funding, mukando
#   You     Settings and everything about the person and their households
#
# A section's items name the controllers that belong to them, so a page deep
# inside a feature (a bill, a loan's repayment) still lights up its item and
# its section, and its back link knows where "up" is.
module NavigationHelper
  NavItem = Struct.new(:key, :label, :icon, :path, :controllers, :sheet, :rail, keyword_init: true) do
    def sheet? = !!sheet
    def rail? = rail != false
  end
  NavSection = Struct.new(:key, :label, :icon, :path, :controllers, :items, keyword_init: true)

  # The shell (rail, top bar, tab bar, sheet) frames every signed-in page with
  # a table to show, and mukando, which has none (@sheet_host). The consent
  # gate, sign-in and other signed-out pages stay bare.
  def shell?
    return @shell if defined?(@shell)
    # The styleguide stays bare: it must show no household data.
    @shell = authenticated? && consent_given? && !@bare_page && controller_path != "styleguides" &&
      (shell_household.present? || @sheet_host.present?)
  end

  # The household the shell shows. Mukando and Settings > agreement load no
  # household, but the person still has a table to go back to.
  def shell_household
    return @shell_household if defined?(@shell_household)
    @shell_household = Current.household || begin
      memberships = Current.user&.memberships&.includes(:household).to_a
      (memberships.find { |m| m.household_id == session[:household_id] } ||
        memberships.reject { |m| m.household.pocket? }.min_by(&:id))&.household
    end
  end

  def nav_sections
    @nav_sections ||= build_nav_sections
  end

  def nav_section(key) = nav_sections.find { |s| s.key == key }

  # The item the current page belongs to (nil on a hub or an unlisted page).
  def nav_current_item
    return @nav_current_item if defined?(@nav_current_item)
    @nav_current_item = nav_sections.flat_map(&:items).find { |item| nav_matches?(item) }
  end

  def nav_current_section
    return @nav_current_section if defined?(@nav_current_section)
    @nav_current_section = nav_sections.find { |s| nav_matches?(s) } ||
      nav_sections.find { |s| s.items.include?(nav_current_item) }
  end

  # aria-current for a section (tab or rail heading): "page" on the hub
  # itself, "true" anywhere inside the section, nothing elsewhere.
  def nav_section_current(section)
    return unless nav_current_section == section
    nav_on?(section.path) ? "page" : "true"
  end

  # aria-current for an item: "page" on its own page, "true" deeper inside it.
  def nav_item_current(item)
    return unless nav_current_item == item
    nav_on?(item.path) ? "page" : "true"
  end

  # "← Bills". Without arguments it goes one level up the navigation: from a
  # bill to Bills, from Bills to Plan, from a sheet's full page to the item or
  # section it belongs to, and to the table when nothing else fits.
  def back_link(text = nil, path = nil, **options)
    text, path = nav_parent unless text && path
    options[:class] = [ "back", options[:class] ].compact.join(" ")
    link_to(safe_join([ icon("arrow-left"), tag.span(text) ]), path, **options)
  end

  def nav_parent
    item = nav_current_item
    section = nav_current_section
    if item && !nav_on?(item.path) && !item.sheet?
      [ item.label, item.path ]
    elsif section && section.key != :table && !nav_on?(section.path)
      section.key == :you ? [ "Settings", settings_path ] : [ section.label, section.path ]
    else
      [ "Table", root_path ]
    end
  end

  # A link that opens its target in the sheet when the item is a sheet.
  def nav_link(item, **options, &block)
    options[:data] = (options[:data] || {}).merge(turbo_frame: "sheet") if item.sheet?
    current = nav_item_current(item)
    options[:aria] = (options[:aria] || {}).merge(current: current) if current
    link_to(item.path, **options, &block)
  end

  def user_initials(user = Current.user)
    user.display_name.to_s.split.map(&:first).join.first(2).upcase.presence || "?"
  end

  private
    def nav_on?(path)
      request.path == path.to_s.split("?").first
    end

    def nav_matches?(node)
      controllers = Array(node.controllers)
      controllers.any? do |c|
        name, action = c.split("#")
        (name.end_with?("/*") ? controller_path.start_with?(name.delete_suffix("*")) : controller_path == name) &&
          (action.nil? || action_name == action)
      end
    end

    def build_nav_sections
      household = shell_household
      sections = []
      if household
        sections << NavSection.new(key: :table, label: "Table", icon: "house", path: root_path,
          controllers: %w[tables arrangements envelopes envelope_groups pockets envelope_picks spends moves cash_ins cash_counts allowances tours settlements write_offs],
          items: [])
        sections << NavSection.new(key: :plan, label: "Plan", icon: "calendar-blank", path: plan_path,
          controllers: %w[hubs#plan], items: [
            NavItem.new(key: :bills, label: "Bills", icon: "bank", path: bills_path, controllers: %w[bills bill_occurrences]),
            NavItem.new(key: :income, label: "Expected income", icon: "arrow-down-left", path: expected_incomes_path,
              controllers: %w[expected_incomes expected_income_occurrences]),
            NavItem.new(key: :shopping, label: "Shopping lists", icon: "basket", path: grocery_lists_path,
              controllers: %w[grocery_lists grocery_items grocery_lists/*]),
            NavItem.new(key: :debt, label: "Paying off debt", icon: "target", path: debt_plan_path,
              controllers: %w[debt_plans debts debts/*]),
            NavItem.new(key: :coach, label: "Coach", icon: "chat-circle-text", path: coach_path,
              controllers: %w[coaches coaches/*])
          ])
      end
      money = []
      if household
        money << NavItem.new(key: :activity, label: "Activity", icon: "clock-counter-clockwise", path: entries_path,
          controllers: %w[entries entry_receipts receipts])
        money << NavItem.new(key: :summary, label: "Month summary", icon: "chart-bar", path: month_summary_path,
          controllers: %w[month_summaries recaps])
        money << NavItem.new(key: :buying, label: "What we buy", icon: "storefront", path: products_path,
          controllers: %w[products purchase_lines])
        money << NavItem.new(key: :stamps, label: "Stamps", icon: "seal-check", path: stamps_path,
          controllers: %w[stamps], rail: false)
        money << NavItem.new(key: :savings, label: "Piggy bank", icon: "piggy-bank", path: piggy_path,
          controllers: %w[piggies], sheet: true)
        if household.loans?
          money << NavItem.new(key: :loans, label: "Loans", icon: "handshake", path: loans_path,
            controllers: %w[loans loans/*])
        end
        money << NavItem.new(key: :investments, label: "Investments", icon: "key", path: investments_path,
          controllers: %w[investments investments/* charge_types])
        money << NavItem.new(key: :funding, label: "Funding sources", icon: "coins", path: funding_sources_path,
          controllers: %w[funding_sources])
        money << NavItem.new(key: :count, label: "Count everything", icon: "calculator", path: count_everything_path,
          controllers: %w[count_everything], rail: false)
        money << NavItem.new(key: :scan, label: "Scan a receipt", icon: "scan", path: new_receipt_scan_path,
          controllers: %w[receipt_scans], rail: false)
      end
      money << NavItem.new(key: :mukando, label: "Mukando", icon: "users-three", path: mukando_root_path,
        controllers: %w[mukando/*])
      sections << NavSection.new(key: :money, label: "Money", icon: "wallet", path: household ? money_path : mukando_root_path,
        controllers: %w[hubs#money], items: money)
      if household
        sections << NavSection.new(key: :you, label: "You", icon: "user-circle", path: settings_path,
          controllers: %w[settings accounts memberships account_closures consents households joins styleguides], items: [])
      end
      sections
    end
end
