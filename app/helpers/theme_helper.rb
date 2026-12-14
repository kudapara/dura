# The viewer's look on <html>: data-accent, data-theme and data-motion
# (Settings > Appearance, docs/brand/BRAND.md). Server-rendered, so the first
# paint is already right: no flash of the wrong theme. Turbo morphs keep
# <html> attributes, and the appearance controller changes them live.
module ThemeHelper
  def theme_user = (Current.user if authenticated?)

  def html_theme_attributes(user = theme_user)
    {
      lang: "en",
      data: {
        accent: user&.accent || "jacaranda",
        theme: user&.appearance || "system",
        motion: user&.motion || "system"
      }
    }
  end

  # Browser chrome colour: the page background. Two metas follow the system
  # setting; a fixed appearance gets one.
  def theme_color_meta_tags(user = theme_user)
    appearance = user&.appearance || "system"
    if appearance == "system"
      safe_join(User::THEME_COLORS.map do |scheme, colour|
        tag.meta(name: "theme-color", content: colour, media: "(prefers-color-scheme: #{scheme})")
      end, "\n")
    else
      tag.meta(name: "theme-color", content: User::THEME_COLORS.fetch(appearance))
    end
  end
end
