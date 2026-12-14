# Building blocks for Dura's emails. Email clients ignore most CSS, so every
# style is inline and the layout is tables. Colours are the brand's light
# neutrals and Jacaranda (docs/brand/BRAND.md); the font is the system stack,
# since webfonts are unreliable in mail. Dark mode is a progressive enhancement in the layout's
# <style> block for clients that support it (Apple Mail, iOS, Outlook.com).
module EmailHelper
  FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif".freeze

  C = {
    bg: "#F6F8FB", card: "#FFFFFF", ink: "#0B1B2B", ink2: "#55657A", line: "#E3E8EF",
    accent: "#5B4FE9", accent_ink: "#FFFFFF", paper: "#F1F4F8", kraft: "#E3E8EF", hand: "#9A5B00"
  }.freeze

  def email_heading(text)
    tag.h1(text, class: "em-ink",
      style: "margin:0 0 14px;font-family:#{FONT};font-size:26px;line-height:32px;font-weight:600;letter-spacing:-0.5px;color:#{C[:ink]};")
  end

  def email_p(text = nil, muted: false, &block)
    tag.p(text || capture(&block), class: (muted ? "em-ink2" : "em-ink"),
      style: "margin:0 0 16px;font-family:#{FONT};font-size:16px;line-height:25px;color:#{muted ? C[:ink2] : C[:ink]};")
  end

  def email_small(text = nil, &block)
    tag.p(text || capture(&block), class: "em-ink2",
      style: "margin:0 0 10px;font-family:#{FONT};font-size:13px;line-height:20px;color:#{C[:ink2]};")
  end

  # Bulletproof pill button: a table cell with the colour, so it survives
  # clients that strip padding from links. Followed in the template by the
  # plain URL for when buttons don't work.
  def email_button(label, url)
    link = link_to(label, url, class: "em-btn-a", target: "_blank", rel: "noopener",
      style: "display:inline-block;padding:15px 30px;font-family:#{FONT};font-size:16px;line-height:20px;font-weight:600;color:#{C[:accent_ink]};text-decoration:none;border-radius:8px;")
    tag.table(role: "presentation", cellpadding: 0, cellspacing: 0, border: 0, style: "margin:8px 0 24px;border-collapse:separate;") do
      tag.tr { tag.td(link, class: "em-btn", bgcolor: C[:accent], style: "border-radius:8px;background:#{C[:accent]};") }
    end
  end

  def email_fallback_link(url)
    email_small do
      safe_join([ "Button not working? Copy this link into your browser:", tag.br,
        link_to(url, url, class: "em-accent", style: "color:#{C[:accent]};word-break:break-all;text-decoration:underline;") ])
    end
  end

  # A soft panel for the one fact that matters (an expiry, a reason). The
  # bar is its own cell: a one-sided border on a rounded box curls into a bracket.
  def email_note(&block)
    tag.table(role: "presentation", width: "100%", cellpadding: 0, cellspacing: 0, border: 0, style: "margin:0 0 20px;border-collapse:separate;") do
      tag.tr do
        tag.td("", width: 5, bgcolor: C[:kraft], style: "width:5px;background:#{C[:kraft]};border-radius:14px 0 0 14px;font-size:1px;line-height:1px;") +
          tag.td(capture(&block), class: "em-paper",
            style: "padding:15px 18px;border-radius:0 14px 14px 0;background:#{C[:paper]};font-family:#{FONT};font-size:14px;line-height:21px;color:#{C[:ink]};")
      end
    end
  end

  def email_divider
    tag.table(role: "presentation", width: "100%", cellpadding: 0, cellspacing: 0, border: 0) do
      tag.tr { tag.td("", class: "em-line", style: "height:1px;line-height:1px;font-size:1px;background:#{C[:line]};padding:0;") }
    end
  end
end
