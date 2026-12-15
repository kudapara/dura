# The brand's colour values for places CSS cannot reach: emails (EmailHelper)
# and anything else rendered outside the browser. These are the same hex values
# as app/assets/stylesheets/tokens.css, by token name; test/models/brand_test.rb
# reads tokens.css and fails if any of them drift. Change both in one commit,
# and docs/brand/BRAND.md with them.
#
# Emails use the default accent (jacaranda), never a member's chosen one: they
# go to whole households and get forwarded (docs/design/audit/system.md 6.2).
module Brand
  # token name (tokens.css, without the leading --) => [light, dark]
  TOKENS = {
    "bg" => %w[#F6F8FB #0A0F17],
    "bg-sunk" => %w[#EEF2F7 #070B11],
    "surface" => %w[#FFFFFF #111926],
    "surface-2" => %w[#F9FBFD #172131],
    "surface-3" => %w[#F1F4F8 #1D2839],
    "text" => %w[#0B1B2B #E8EEF6],
    "text-2" => %w[#55657A #9AA8BA],
    "text-3" => %w[#617083 #8190A4],
    "line" => [ "#E3E8EF", nil ],          # dark is rgb(255 255 255 / .09): see SOLID_DARK
    "line-strong" => [ "#878F9A", nil ],   # dark is rgb(255 255 255 / .36)
    "pos" => %w[#06794F #3FCF8E],
    "neg" => %w[#C0362C #FF8577],
    "warn" => %w[#9A5B00 #F2B25C],
    "info" => %w[#1F5FBF #7FB2FF],
    "accent" => %w[#5B4FE9 #6E62E6],
    "accent-text" => %w[#5B4FE9 #867EFF]
  }.freeze

  # Email clients cannot blend a translucent hairline, so the dark lines are
  # the token composited over the dark surface (#111926).
  SOLID_DARK = { "line" => "#262E3A", "line-strong" => "#676C74" }.freeze

  ON_ACCENT = "#FFFFFF".freeze

  def self.light(name) = TOKENS.fetch(name).first
  def self.dark(name) = TOKENS.fetch(name).last || SOLID_DARK.fetch(name)

  # The -soft tints: color-mix(in oklab, <colour> <pct>%, <surface>), as tokens.css writes them.
  def self.soft(name, scheme = :light, pct: 12)
    pick = scheme == :dark ? method(:dark) : method(:light)
    mix_oklab(pick.(name), pick.("surface"), pct / 100.0)
  end

  def self.mix_oklab(a, b, t)
    la, lb = to_oklab(a), to_oklab(b)
    from_oklab(la.zip(lb).map { |x, y| x * t + y * (1 - t) })
  end

  def self.to_oklab(hex)
    r, g, b = hex.delete("#").scan(/../).map { |c| lin(c.to_i(16) / 255.0) }
    l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    [ 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s ]
  end

  def self.from_oklab((ll, aa, bb))
    l = (ll + 0.3963377774 * aa + 0.2158037573 * bb)**3
    m = (ll - 0.1055613458 * aa - 0.0638541728 * bb)**3
    s = (ll - 0.0894841775 * aa - 1.2914855480 * bb)**3
    rgb = [ 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s ]
    "#" + rgb.map { |c| (gamma(c).clamp(0, 1) * 255).round.to_s(16).rjust(2, "0").upcase }.join
  end

  def self.lin(c) = c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4
  def self.gamma(c) = c <= 0.0031308 ? 12.92 * c : 1.055 * c**(1 / 2.4) - 0.055
  private_class_method :lin, :gamma
end
