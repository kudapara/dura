# Building blocks for Dura's emails. Email clients ignore most CSS, so every
# style is inline and the layout is tables. Every colour comes from Brand (the
# same values as tokens.css, checked by test/models/brand_test.rb): neutrals,
# the default accent, and the status colours. Dark mode is a progressive
# enhancement: the layout's <style> block swaps the em-* classes to DARK for
# clients that honour prefers-color-scheme (Apple Mail, iOS Mail, Outlook.com).
module EmailHelper
  # Geist where the client loads webfonts (Apple Mail); a close system face elsewhere.
  FONT = "Geist,-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif".freeze
  MONO = "'Geist Mono',ui-monospace,SFMono-Regular,Menlo,Consolas,monospace".freeze

  def self.palette(scheme)
    get = ->(name) { scheme == :dark ? Brand.dark(name) : Brand.light(name) }
    {
      bg: get.("bg"), card: get.("surface"), panel: get.("surface-3"), ink: get.("text"), ink2: get.("text-2"),
      ink3: get.("text-3"), line: get.("line"), line_strong: get.("line-strong"),
      accent: get.("accent"), accent_text: get.("accent-text"), accent_ink: Brand::ON_ACCENT,
      pos: get.("pos"), neg: get.("neg"), warn: get.("warn"),
      pos_soft: Brand.soft("pos", scheme), neg_soft: Brand.soft("neg", scheme), warn_soft: Brand.soft("warn", scheme)
    }.tap do |c|
      # older names, kept so a template written before the rebrand still renders
      c[:paper] = c[:panel]; c[:kraft] = c[:line]; c[:hand] = c[:warn]
    end.freeze
  end

  C = palette(:light)
  DARK = palette(:dark)

  # The dark-mode rules for the layout's <style> block, from DARK.
  def self.dark_css
    d = DARK
    {
      ".em-bg" => "background:#{d[:bg]} !important;",
      ".em-card" => "background:#{d[:card]} !important;border-color:#{d[:line]} !important;",
      ".em-panel,.em-paper" => "background:#{d[:panel]} !important;color:#{d[:ink]} !important;",
      ".em-ink" => "color:#{d[:ink]} !important;",
      ".em-ink2" => "color:#{d[:ink2]} !important;",
      ".em-ink3" => "color:#{d[:ink3]} !important;",
      ".em-accent" => "color:#{d[:accent_text]} !important;",
      ".em-btn" => "background:#{d[:accent]} !important;",
      ".em-btn-a" => "color:#{d[:accent_ink]} !important;",
      ".em-line" => "background:#{d[:line]} !important;",
      ".em-rule" => "border-color:#{d[:line]} !important;",
      ".em-pos" => "color:#{d[:pos]} !important;",
      ".em-neg" => "color:#{d[:neg]} !important;",
      ".em-warn" => "color:#{d[:warn]} !important;",
      ".em-pos-soft" => "background:#{d[:pos_soft]} !important;color:#{d[:pos]} !important;",
      ".em-neg-soft" => "background:#{d[:neg_soft]} !important;color:#{d[:neg]} !important;",
      ".em-warn-soft" => "background:#{d[:warn_soft]} !important;color:#{d[:warn]} !important;",
      ".em-logo-light" => "display:none !important;",
      ".em-logo-dark" => "display:block !important;max-height:none !important;overflow:visible !important;"
    }.map { |sel, rule| "#{sel}{#{rule}}" }.join("\n        ")
  end

  def email_heading(text)
    tag.h1(text, class: "em-ink",
      style: "margin:0 0 12px;font-family:#{FONT};font-size:24px;line-height:30px;font-weight:600;letter-spacing:-0.4px;color:#{C[:ink]};")
  end

  def email_subheading(text)
    tag.h2(text, class: "em-ink",
      style: "margin:24px 0 8px;font-family:#{FONT};font-size:17px;line-height:24px;font-weight:600;letter-spacing:-0.2px;color:#{C[:ink]};")
  end

  def email_p(text = nil, muted: false, &block)
    tag.p(text || capture(&block), class: (muted ? "em-ink2" : "em-ink"),
      style: "margin:0 0 16px;font-family:#{FONT};font-size:15px;line-height:24px;color:#{muted ? C[:ink2] : C[:ink]};")
  end

  def email_small(text = nil, &block)
    tag.p(text || capture(&block), class: "em-ink2",
      style: "margin:0 0 10px;font-family:#{FONT};font-size:13px;line-height:20px;color:#{C[:ink2]};")
  end

  # A label above a figure, e.g. "Cash in envelopes" / "$1,284.50".
  def email_figure(label, value, note: nil)
    safe_join([
      tag.p(label, class: "em-ink2", style: "margin:0;font-family:#{FONT};font-size:12px;line-height:16px;font-weight:500;color:#{C[:ink2]};"),
      tag.p(value, class: "em-ink", style: "margin:4px 0 0;font-family:#{FONT};font-size:26px;line-height:30px;font-weight:600;letter-spacing:-0.6px;color:#{C[:ink]};font-variant-numeric:tabular-nums;"),
      (tag.p(note, class: "em-ink2", style: "margin:4px 0 0;font-family:#{FONT};font-size:12px;line-height:17px;color:#{C[:ink2]};") if note)
    ].compact)
  end

  # A small status label: tone :pos, :neg or :warn.
  def email_badge(text, tone)
    tag.span(text, class: "em-#{tone}-soft",
      style: "display:inline-block;padding:1px 6px;border-radius:4px;background:#{C[:"#{tone}_soft"]};color:#{C[tone]};font-family:#{FONT};font-size:11px;line-height:17px;font-weight:600;vertical-align:1px;")
  end

  # Bulletproof button: the colour is on a table cell, so it survives clients
  # that strip padding from links (Outlook draws it square; the rest 8 px).
  # Follow it with email_fallback_link for when buttons don't work.
  def email_button(label, url)
    link = link_to(label, url, class: "em-btn-a", target: "_blank", rel: "noopener",
      style: "display:inline-block;padding:12px 22px;font-family:#{FONT};font-size:15px;line-height:20px;font-weight:600;color:#{C[:accent_ink]};text-decoration:none;border-radius:8px;mso-padding-alt:0;")
    tag.table(role: "presentation", cellpadding: 0, cellspacing: 0, border: 0, style: "margin:8px 0 24px;border-collapse:separate;") do
      tag.tr { tag.td(link, class: "em-btn", bgcolor: C[:accent], style: "border-radius:8px;background:#{C[:accent]};mso-padding-alt:12px 22px;") }
    end
  end

  def email_fallback_link(url)
    email_small do
      safe_join([ "Button not working? Copy this link into your browser:", tag.br,
        link_to(url, url, class: "em-accent", style: "color:#{C[:accent_text]};word-break:break-all;text-decoration:underline;") ])
    end
  end

  # A quiet tinted panel for the one fact that matters (an expiry, a reason, a bill).
  def email_note(&block)
    tag.table(role: "presentation", width: "100%", cellpadding: 0, cellspacing: 0, border: 0, style: "margin:0 0 16px;border-collapse:separate;") do
      tag.tr do
        tag.td(capture(&block), class: "em-panel",
          style: "padding:14px 16px;border-radius:8px;background:#{C[:panel]};font-family:#{FONT};font-size:14px;line-height:21px;color:#{C[:ink]};")
      end
    end
  end

  # Rows of [label, detail, amount] inside a panel, with hairlines between; the
  # list a digest or a receipt is made of. total: [label, amount] adds a closing row.
  def email_rows(rows, title: nil, aside: nil, total: nil)
    cell = "font-family:#{FONT};font-size:14px;line-height:20px;color:#{C[:ink]};"
    head = if title
      tag.tr do
        tag.td(title, class: "em-ink", style: "padding:14px 16px 8px;#{cell}font-size:14px;font-weight:600;") +
          tag.td(aside.to_s, align: "right", class: "em-ink2", style: "padding:14px 16px 8px;#{cell}font-size:13px;color:#{C[:ink2]};")
      end
    end
    body = rows.each_with_index.map do |(label, detail, amount), i|
      rule = (title || i.positive?) ? "border-top:1px solid #{C[:line]};" : ""
      tag.tr do
        tag.td(class: "em-ink em-rule", style: "padding:10px 12px 10px 16px;#{rule}#{cell}") do
          safe_join([ label, (safe_join([ tag.br, tag.span(detail, class: "em-ink2", style: "font-size:12px;line-height:17px;color:#{C[:ink2]};") ]) if detail.present?) ].compact)
        end +
          tag.td(amount, align: "right", valign: "top", class: "em-ink em-rule",
            style: "padding:10px 16px 10px 0;#{rule}#{cell}font-weight:600;white-space:nowrap;font-variant-numeric:tabular-nums;")
      end
    end
    foot = if total
      tag.tr do
        tag.td(total.first, class: "em-ink em-rule", style: "padding:12px 12px 14px 16px;border-top:1px solid #{C[:line_strong]};#{cell}font-weight:600;") +
          tag.td(total.last, align: "right", class: "em-ink em-rule", style: "padding:12px 16px 14px 0;border-top:1px solid #{C[:line_strong]};#{cell}font-weight:600;white-space:nowrap;font-variant-numeric:tabular-nums;")
      end
    end
    tag.table(role: "presentation", width: "100%", cellpadding: 0, cellspacing: 0, border: 0, class: "em-panel",
      style: "margin:4px 0 20px;border-collapse:separate;background:#{C[:panel]};border-radius:8px;") do
      safe_join([ head, *body, foot, (tag.tr { tag.td("", colspan: 2, style: "padding:0 0 4px;font-size:1px;line-height:1px;") } unless foot) ].compact)
    end
  end

  def email_divider
    tag.table(role: "presentation", width: "100%", cellpadding: 0, cellspacing: 0, border: 0, style: "margin:8px 0 20px;") do
      tag.tr { tag.td("", class: "em-line", style: "height:1px;line-height:1px;font-size:1px;background:#{C[:line]};padding:0;") }
    end
  end
end
