# Envelope colours were free hex (a kraft-paper palette). The rebrand keeps ten
# named colours (docs/brand/BRAND.md) and stores the key. Every stored value
# maps to one: the old palette by hand (so the six default envelopes stay six
# different colours), anything else to the nearest in OKLab.
class EnvelopeColoursToBrandKeys < ActiveRecord::Migration[8.1]
  OLD_PALETTE = {
    "#cda772" => "amber", "#e2b46b" => "clay", "#b9c98e" => "olive", "#9ec1c6" => "teal",
    "#d9a3a0" => "rose", "#c7b2d6" => "plum", "#e6d3a3" => "slate", "#a9b8a0" => "green",
    "#f2a7b5" => "rose" # the piggy
  }.freeze
  KEYS = %w[amber blue rose teal plum green clay olive slate ink].freeze

  def up
    select_values("SELECT DISTINCT color FROM envelopes").each do |stored|
      key = OLD_PALETTE[stored.to_s.downcase] || Envelope.color_key(stored)
      key = "slate" unless KEYS.include?(key)
      execute "UPDATE envelopes SET color = #{quote(key)} WHERE color = #{quote(stored)}"
    end
    change_column_default :envelopes, :color, from: "#CDA772", to: "slate"
    add_check_constraint :envelopes, "color IN (#{KEYS.map { quote(it) }.join(", ")})", name: "envelopes_color_key"
  end

  def down
    remove_check_constraint :envelopes, name: "envelopes_color_key"
    change_column_default :envelopes, :color, from: "slate", to: "#CDA772"
    Envelope::HEX.each { |key, hex| execute "UPDATE envelopes SET color = #{quote(hex)} WHERE color = #{quote(key)}" }
  end
end
