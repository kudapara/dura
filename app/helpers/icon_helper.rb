module IconHelper
  ICON_DIR = Rails.root.join("app/assets/images/icons")
  ICON_CACHE = {} # rubocop:disable Style/MutableConstant -- per-process SVG cache

  # Inline Phosphor icon (MIT, app/assets/images/icons, regular weight: the
  # 1.5 px line set). Add new ones from @phosphor-icons/core assets/regular.
  # Decorative by default; pass label: to expose it to assistive tech.
  def icon(name, label: nil, css: nil)
    svg = ICON_CACHE[name] ||= File.read(ICON_DIR.join("#{name}.svg")).strip.freeze
    # width/height 1em: on a slow connection the icon is text-sized before the CSS arrives.
    attrs = %(class="#{[ "ico", css ].compact.join(" ")}" width="1em" height="1em")
    attrs += label ? %( role="img" aria-label="#{ERB::Util.html_escape(label)}") : %( aria-hidden="true" focusable="false")
    svg.sub("<svg ", "<svg #{attrs} ").html_safe # rubocop:disable Rails/OutputSafety -- trusted vendored files
  end
end
