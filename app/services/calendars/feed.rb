module Calendars
  # The private .ics feed for one membership: the household's bill due dates as
  # all-day events, for Google Calendar, Apple Calendar or anything that reads
  # iCalendar. The URL carries a signed token (Membership#calendar_feed_token),
  # so it is a secret: revoking it in Settings kills every old copy.
  #
  # Titles carry the bill name. Amounts are only included when that person
  # turned them on, because calendar apps sync the feed widely (to other
  # devices, and to the calendar provider).
  #
  # Membership#calendar_scope "mine" keeps only the bills that member is
  # responsible for (Bill#responsible_user_ids); "all" (the default) is every
  # bill, as before.
  #
  # Paydays belong here once the income card lands; today bills are the only
  # dated plan Dura keeps.
  class Feed
    WINDOW_BACK = 2.months
    WINDOW_AHEAD = 12.months
    PRODID = "-//Muchiround//Dura bills//EN".freeze

    def initialize(membership, now: Time.current)
      @membership = membership
      @household = membership.household
      @now = now
    end

    def occurrences
      from = @household.today - WINDOW_BACK
      to = @household.today + WINDOW_AHEAD
      Bills::Occurrences.ensure_for(@household, from: from, to: to)
      list = @household.bill_occurrences.includes(bill: %i[envelope shares]).where(due_on: from..to).ordered
      return list unless @membership.calendar_scope == "mine"

      member_ids = @household.memberships.order(:user_id).pluck(:user_id)
      list.select { |o| o.bill.responsible_user_ids(member_ids).include?(@membership.user_id) }
    end

    def to_ics
      lines = [ "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:#{PRODID}", "CALSCALE:GREGORIAN", "METHOD:PUBLISH",
                "X-WR-CALNAME:#{escape("Dura bills · #{@household.name}")}", "X-WR-TIMEZONE:#{@household.time_zone}" ]
      occurrences.each { |occurrence| lines.concat(event_lines(occurrence)) }
      lines << "END:VCALENDAR"
      lines.flat_map { |line| fold(line) }.join("\r\n") + "\r\n"
    end

    private
      def event_lines(occurrence)
        [
          "BEGIN:VEVENT",
          "UID:bill-occurrence-#{occurrence.id}@dura.muchiround.com",
          "DTSTAMP:#{@now.utc.strftime("%Y%m%dT%H%M%SZ")}",
          "DTSTART;VALUE=DATE:#{occurrence.due_on.strftime("%Y%m%d")}",
          "DTEND;VALUE=DATE:#{(occurrence.due_on + 1).strftime("%Y%m%d")}",
          "SUMMARY:#{escape(summary(occurrence))}",
          "DESCRIPTION:#{escape(description(occurrence))}",
          "CATEGORIES:Bills",
          "TRANSP:TRANSPARENT",
          "END:VEVENT"
        ]
      end

      def summary(occurrence)
        name = occurrence.bill.name
        return name unless @membership.calendar_show_amounts

        "#{name} · #{@household.format_money(occurrence.remaining_cents)} due"
      end

      def description(occurrence)
        parts = [ "From #{occurrence.bill.envelope.label}" ]
        parts << "#{@household.format_money(occurrence.remaining_cents)} still due" if @membership.calendar_show_amounts
        parts << (occurrence.paid? ? "Paid" : occurrence.skipped? ? "Skipped" : "Not paid yet")
        parts.join(" · ")
      end

      # RFC 5545: backslash, comma, semicolon and newlines are escaped.
      def escape(text)
        text.to_s.gsub(/\r\n?/, "\n").gsub(/[\\;,\n]/) { |char| char == "\n" ? "\\n" : "\\#{char}" }
      end

      # RFC 5545 line folding: 75 octets, continuation lines start with a space.
      def fold(line)
        return [ line ] if line.bytesize <= 75

        folded = []
        rest = line.dup
        while rest.bytesize > 75
          cut = 75
          cut -= 1 while cut.positive? && (rest.byteslice(0, cut).bytes.last & 0xC0) == 0x80
          folded << rest.byteslice(0, cut)
          rest = rest.byteslice(cut, rest.bytesize)
          rest = " " + rest
        end
        folded << rest
        folded
      end
  end
end
