# Settings > Account > Devices: a browser's user-agent string as a person
# would say it ("Chrome on Android"), and the icon for it. Deliberately small:
# the common browsers and systems, then a plain fallback. Never the raw string.
module DevicesHelper
  BROWSERS = [
    [ /EdgA?\//, "Edge" ], [ /OPR\/|Opera/, "Opera" ], [ /SamsungBrowser/, "Samsung Internet" ],
    [ /Firefox\/|FxiOS/, "Firefox" ], [ /CriOS|Chrome\//, "Chrome" ], [ /Safari\//, "Safari" ],
    [ /\Acurl|Ruby|python|Go-http/i, "A script" ]
  ].freeze
  SYSTEMS = [
    [ /iPhone/, "iPhone" ], [ /iPad/, "iPad" ], [ /Android/, "Android" ], [ /CrOS/, "ChromeOS" ],
    [ /Windows/, "Windows" ], [ /Mac OS X|Macintosh/, "Mac" ], [ /Linux/, "Linux" ]
  ].freeze
  PHONES = %w[iPhone Android iPad].freeze

  def device_name(user_agent)
    ua = user_agent.to_s
    return "Unknown device" if ua.blank?
    browser = BROWSERS.find { |re, _| ua.match?(re) }&.last
    system = SYSTEMS.find { |re, _| ua.match?(re) }&.last
    return "Dura on #{system}" if ua.include?("Dura/") && system
    [ browser, system ].compact.join(" on ").presence || "Unknown device"
  end

  def device_icon(user_agent)
    system = SYSTEMS.find { |re, _| user_agent.to_s.match?(re) }&.last
    PHONES.include?(system) ? "device-mobile" : "desktop"
  end

  # "Active now", "Last seen 3 days ago", or when it signed in if never seen since.
  def device_seen(session)
    seen = session.last_used_at || session.created_at
    return "Active now" if seen > 10.minutes.ago
    "Last seen #{time_ago_in_words(seen)} ago"
  end
end
