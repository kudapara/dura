# The Dura logo, inlined from app/assets/images/brand (both files are
# currentColor, so the logo takes the text colour of where it sits: Ink on
# light, white on dark or on the accent). The wordmark is a logo, never typed:
# always use this helper rather than writing "dura" in a heading.
module BrandHelper
  BRAND_DIR = Rails.root.join("app/assets/images/brand")
  BRAND_FILES = { wordmark: "dura-wordmark.svg", mark: "dura-mark.svg" }.freeze
  BRAND_CACHE = {} # rubocop:disable Style/MutableConstant -- per-process SVG cache

  # brand_logo(:wordmark) / brand_logo(:mark, css: "x", label: "Dura home")
  # label: nil makes it decorative (aria-hidden), for when a link already names it.
  def brand_logo(kind = :wordmark, css: nil, label: "Dura")
    svg = BRAND_CACHE[kind] ||= File.read(BRAND_DIR.join(BRAND_FILES.fetch(kind))).strip
      .sub(/ role="img"/, "").sub(/ aria-label="[^"]*"/, "").freeze
    attrs = %(class="#{[ "brand-#{kind}", css ].compact.join(" ")}" focusable="false")
    attrs += label ? %( role="img" aria-label="#{ERB::Util.html_escape(label)}") : %( aria-hidden="true")
    svg.sub("<svg ", "<svg #{attrs} ").html_safe # rubocop:disable Rails/OutputSafety -- trusted brand files
  end
end
