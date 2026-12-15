# Structured data (schema.org JSON-LD) and shared bits for the public pages.
module SeoHelper
  ORG_NAME = "Kudapara Pty Ltd".freeze
  ORG_URL = "https://kudapara.com".freeze

  # <script type="application/ld+json"> with the CSP nonce. json_escape keeps
  # "</script>" and friends inside strings from closing the tag.
  def json_ld(data)
    tag.script(json_escape(data.to_json).html_safe, type: "application/ld+json", nonce: content_security_policy_nonce) # rubocop:disable Rails/OutputSafety -- escaped above
  end

  def organization_ld
    { "@type" => "Organization", "@id" => "#{root_url}#org", "name" => ORG_NAME, "url" => root_url, "sameAs" => [ ORG_URL ],
      "logo" => { "@type" => "ImageObject", "url" => "#{root_url}icon-512.png", "width" => 512, "height" => 512 } }
  end

  def website_ld
    { "@type" => "WebSite", "@id" => "#{root_url}#website", "name" => "Dura", "url" => root_url,
      "description" => "A shared cash envelope budget for households.", "inLanguage" => "en",
      "publisher" => { "@id" => "#{root_url}#org" } }
  end

  # Only what is true today: free at present (Terms section 9), installable from
  # the browser, and the features that ship. Keep in step with the landing page.
  def software_ld
    { "@type" => "WebApplication", "@id" => "#{root_url}#app", "name" => "Dura", "url" => root_url,
      "applicationCategory" => "FinanceApplication", "operatingSystem" => "Any (web browser, installable)",
      "browserRequirements" => "Requires a modern web browser",
      "description" => "A cash envelope budget for the whole household. Share out the cash, record each spend, " \
                       "and everyone in the household sees what is left the moment it changes.",
      "offers" => { "@type" => "Offer", "price" => "0", "priceCurrency" => "USD" },
      "image" => image_url("landing/og.jpg"),
      "screenshot" => image_url("landing/app-rudo-toast-780.webp"),
      "featureList" => [
        "Shared cash envelopes that update live for everyone in the household",
        "IOUs between envelopes when one envelope's cash pays for another",
        "Bills with reminders by email or push notification",
        "A savings piggy with dated goals",
        "Mukando savings groups with contributions, payout order, loans and share-out",
        "Receipt reading by photo, PDF or forwarded email, reviewed before anything is deducted",
        "An optional AI coach that sees only your household and drafts changes you confirm",
        "Export of your household's records as CSV or JSON"
      ],
      "publisher" => { "@id" => "#{root_url}#org" } }
  end

  def breadcrumbs_ld(*crumbs)
    { "@type" => "BreadcrumbList", "itemListElement" => crumbs.each_with_index.map do |(name, url), i|
      { "@type" => "ListItem", "position" => i + 1, "name" => name, "item" => url }
    end }
  end

  def graph_ld(*nodes)
    json_ld({ "@context" => "https://schema.org", "@graph" => nodes })
  end
end
