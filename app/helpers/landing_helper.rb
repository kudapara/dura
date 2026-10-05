module LandingHelper
  # <picture> with AVIF + WebP sources (and optional dark-mode variant) for an
  # image pre-sized under app/assets/images/landing/<name>-<width>.<ext>.
  def landing_picture(name, widths:, sizes:, alt:, width:, height:, dark: nil, eager: false, css: nil)
    sources = []
    if dark
      %w[avif webp].each do |fmt|
        sources << tag.source(type: "image/#{fmt}", media: "(prefers-color-scheme: dark)", srcset: landing_srcset(dark, widths, fmt), sizes: sizes)
      end
    end
    sources << tag.source(type: "image/avif", srcset: landing_srcset(name, widths, "avif"), sizes: sizes)
    img = image_tag("landing/#{name}-#{widths.last}.webp", srcset: landing_srcset(name, widths, "webp"), sizes: sizes, alt: alt,
                    width: width, height: height, class: css, decoding: "async",
                    loading: eager ? "eager" : "lazy", fetchpriority: (eager ? "high" : nil))
    tag.picture(safe_join(sources + [ img ]))
  end

  def landing_srcset(name, widths, fmt)
    widths.map { |w| "#{image_path("landing/#{name}-#{w}.#{fmt}")} #{w}w" }.join(", ")
  end
end
