# Mukando screens (M13, M14). Words people see about the group's book.
module MukandoHelper
  TERMS_SECTION_4 = "section-4-money-records-only".freeze

  # T-2 (Legal rulings 5.5), word for word, on every mukando screen, with
  # "Terms" linked to the Terms of Use section 4.
  def mukando_footer
    tag.footer(class: "mk-footer", id: "mukando-footer") do
      safe_join([ "Dura only keeps your group's records. Your money stays with your members: Dura never holds or moves it. ",
        link_to("Terms", terms_path(anchor: TERMS_SECTION_4)) ])
    end
  end

  def mukando_back(group = nil)
    group&.persisted? ? back_link(group.name, mukando_group_path(group)) : back_link("Mukando", mukando_root_path)
  end

  def mukando_date(date) = l(date, format: "%-d %b %Y")

  # Month 2 (5 Dec 2026).
  def mukando_month(cycle, index)
    "Month #{index + 1} (#{mukando_date(cycle.due_on(index))})"
  end

  # R23: confirmed and waiting are never shown as the same thing.
  def mukando_status(entry)
    text, css = case entry.status
    when "confirmed" then [ "Confirmed", "ok" ]
    when "disputed" then [ "Disputed", "bad" ]
    when "reversed" then [ "Reversed", "off" ]
    else [ "Waiting for confirmation", "wait" ]
    end
    tag.span(text, class: "mk-pill #{css}")
  end

  # Where the money went: "into Rudo — EcoCash", "from Chipo's cash".
  def mukando_where(entry)
    if entry.from_location && entry.to_location then "#{entry.from_location.label} → #{entry.to_location.label}"
    elsif entry.to_location then "into #{entry.to_location.label}"
    elsif entry.from_location then "from #{entry.from_location.label}"
    end
  end

  # Who still has to answer an entry, by first name.
  def mukando_waiting_on(entry)
    names = entry.confirmations.select(&:pending?).map { it.member.display_name }
    names.any? ? "Waiting for #{names.to_sentence}" : nil
  end

  def mukando_location_options(locations, selected)
    options_for_select(locations.map { [ it.name, it.id ] }, selected)
  end
end
