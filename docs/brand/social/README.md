# Social cards

`app/assets/images/landing/og.jpg` (1200 x 630) and one card per guide under
`app/assets/images/landing/og/guides/<slug>.jpg` are screenshots of real HTML:
the landing page's own CSS and hero markup, rendered by headless Chrome. Re-run
after a brand or copy change, with the dev server on `BASE`:

    bin/rails runner 'puts Guide.all.map { |g| { slug: g.slug, title: g.title, category: g.category,
      meta: g.release? ? "Released #{g.published.strftime("%-d %B %Y")}" : "#{g.reading_minutes} min read" } }.to_json' > /tmp/guides.json
    # glyph.svg: the <svg> line from app/views/landing/_granary.html.erb
    BASE=http://127.0.0.1:3000 GUIDES=/tmp/guides.json GLYPH=/tmp/glyph.svg \
      node docs/brand/social/render-og.mjs app/assets/images/landing guides

Needs Node with `playwright-core` and a Chrome binary (the path is in the script).
A guide without a card falls back to `og.jpg`.
