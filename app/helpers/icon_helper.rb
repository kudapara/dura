module IconHelper
  ICON_DIR = Rails.root.join("app/assets/images/icons")
  ICON_CACHE = {} # rubocop:disable Style/MutableConstant -- per-process SVG cache

  # Inline Phosphor icon (MIT, app/assets/images/icons, regular weight).
  # Decorative by default; pass label: to expose it to assistive tech.
  def icon(name, label: nil, css: nil)
    svg = ICON_CACHE[name] ||= File.read(ICON_DIR.join("#{name}.svg")).strip.freeze
    attrs = %(class="#{[ "ico", css ].compact.join(" ")}")
    attrs += label ? %( role="img" aria-label="#{ERB::Util.html_escape(label)}") : %( aria-hidden="true" focusable="false")
    svg.sub("<svg ", "<svg #{attrs} ").html_safe # rubocop:disable Rails/OutputSafety -- trusted vendored files
  end
end
