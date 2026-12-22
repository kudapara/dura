require "test_helper"

# Public, signed-out surface: guides, SEO files, and the PWA manifest/worker.
class PublicPagesTest < ActionDispatch::IntegrationTest
  test "guides index lists every guide with structured data" do
    get guides_path
    assert_response :success
    Guide.all.each { |guide| assert_select "a[href=?]", guide_path(guide) }
    assert_select "link[rel=canonical][href=?]", guides_url
    assert_select "h1", count: 1
    assert_includes ld_types, "CollectionPage"
  end

  test "each guide renders with canonical, article and FAQ schema" do
    Guide.all.each do |guide|
      get guide_path(guide)
      assert_response :success
      assert_select "title", guide.seo_title
      assert_select "meta[name=description][content=?]", guide.description
      assert_select "link[rel=canonical][href=?]", guide_url(guide)
      assert_select "meta[property='og:type'][content=article]"
      assert_select "h1", { count: 1, text: guide.title }
      assert_select ".toc a", guide.headings.size
      if guide.faq.any?
        assert_equal %w[Organization WebSite BreadcrumbList Article FAQPage].sort, ld_types.sort, guide.slug
        faq = ld_graph.find { |node| node["@type"] == "FAQPage" }
        assert_equal guide.faq.map(&:q), faq["mainEntity"].map { |q| q["name"] }
      else
        # An empty FAQPage is invalid structured data: leave it out.
        assert_equal %w[Organization WebSite BreadcrumbList Article].sort, ld_types.sort, guide.slug
      end
      article = ld_graph.find { |node| node["@type"] == "Article" }
      assert_equal guide.published.iso8601, article["datePublished"]
    end
  end

  test "guides index lists the releases newest first under What's new, after the guides" do
    get guides_path
    assert_response :success
    assert_select "section.shelf-releases h2#whats-new", "What's new"
    hrefs = css_select("section.shelf-releases a.shelf-item").map { |a| a["href"] }
    assert_equal Guide.releases.map { |g| guide_path(g) }, hrefs
    assert_equal Guide.releases.map(&:published).sort.reverse, Guide.releases.map(&:published)
    assert_equal guide_path("more-notifications-dates-groups-and-the-coach"), hrefs.first
    assert_equal guide_path("notifications-know-when-money-moves"), hrefs[1]
    assert_equal guide_path("what-we-buy-item-by-item"), hrefs[2]
    assert_equal guide_path("investments-a-stand-a-car-shares"), hrefs[3]
    assert_equal guide_path("dura-has-a-new-look"), hrefs[4]
    assert_equal guide_path("getting-around-dura-the-tab-bar-plan-and-money"), hrefs[5]
    assert_equal guide_path("record-a-spend-cash-in-and-move-in-one-sheet"), hrefs[6]
    assert_equal guide_path("sound-and-motion-in-dura"), hrefs[7]
    assert_equal guide_path("zig-rand-and-us-dollars-in-one-household"), hrefs[8]
    assert_equal guide_path("whose-bill-whose-envelope"), hrefs[9]
    assert_equal guide_path("coach-drafts-changes-you-confirm"), hrefs[10]
    assert_equal guide_path("shared-shopping-list"), hrefs[11]
    assert_equal guide_path("paying-off-debt"), hrefs[12]
    assert_equal guide_path("upload-receipts-from-your-phone-or-computer"), hrefs[13]
    assert_equal guide_path("monthly-and-yearly-recap"), hrefs[14]
    assert_equal guide_path("savings-goals-with-a-date"), hrefs[15]
    assert_equal guide_path("expected-income-and-payday-plan"), hrefs[16]
    assert_equal guide_path("bill-reminders-and-calendar-feed"), hrefs[17]
    assert_equal guide_path("bills-with-due-dates"), hrefs[18]
    assert_equal guide_path("notes-on-moves-and-long-rows"), hrefs[19]
    assert_equal guide_path("forgiving-a-debt-between-envelopes"), hrefs[20]
    assert_equal guide_path("mukando-your-savings-group-on-the-record"), hrefs[21]
    assert_equal guide_path("household-loans-from-the-piggy"), hrefs[22], "same date as release 10, but newer"
    assert_equal guide_path("dura-news-controls-and-closing-your-account"), hrefs[23], "same date as release 8, but newer"
    assert_select "section.shelf-releases .shelf-meta time[datetime=?]", "2026-10-28", text: "28 October 2026"
    assert_equal [ "Money basics", "Using Dura", "Make it fun", "What's new" ], css_select("section.shelf h2").map(&:text)
    ordinary = css_select("section.shelf:not(.shelf-releases) a.shelf-item").map { |a| a["href"] }
    assert_equal Guide.all.reject(&:release?).map { |g| guide_path(g) }, ordinary
  end

  test "each release renders signed out with its date and links to the previous and next release" do
    Guide.releases.each do |release|
      get guide_path(release)
      assert_response :success, release.slug
      assert_select ".guide-meta .released time[datetime=?]", release.published.iso8601, text: release.published.strftime("%-d %B %Y")
      assert_select ".guide-meta", text: /Released #{release.published.strftime("%-d %B %Y")}/
      assert_select "nav.release-nav a[rel=prev][href=?]", guide_path(release.previous_release) if release.previous_release
      assert_select "nav.release-nav a[rel=next][href=?]", guide_path(release.next_release) if release.next_release
      assert_select "nav.release-nav a[rel=prev]", count: release.previous_release ? 1 : 0
      assert_select "nav.release-nav a[rel=next]", count: release.next_release ? 1 : 0
      assert_select ".more a.shelf-item", 3
      assert_select ".more .shelf-cat", text: "Releases", count: 0
    end
    newest, oldest = Guide.releases.first, Guide.releases.last
    get guide_path(newest)
    assert_select "nav.release-nav a[rel=prev]", text: /#{Regexp.escape(Guide.releases[1].title)}/
    get guide_path(oldest)
    assert_select "nav.release-nav a[rel=next]", text: /#{Regexp.escape(Guide.releases[-2].title)}/
  end

  test "a release with an empty FAQ renders cleanly" do
    release = Guide.releases.find { |g| g.faq.empty? }
    get guide_path(release)
    assert_response :success
    assert_select "#faq", 0
    assert_select ".toc a", release.headings.size
    assert_not_includes css_select(".toc a").map(&:text), "Frequently asked questions"
    assert_not_includes response.body, "FAQPage"
  end

  test "ordinary guides keep Updated and no release links" do
    guide = Guide.find("getting-started-with-dura")
    get guide_path(guide)
    assert_select ".guide-meta", text: /Updated/
    assert_select ".guide-meta .released", 0
    assert_select "nav.release-nav", 0
  end

  test "unknown guide is a 404" do
    get guide_path("no-such-guide")
    assert_response :not_found
  end

  test "landing links to the guides and carries app structured data" do
    get root_path
    # "Start here" in the footer: the first guide of each learning category.
    # Release notes stay on /guides#whats-new.
    assert_select "footer .read a[href^='/guides/']", Guide::CATEGORIES.size - 1
    assert_select ".read a[href=?]", guide_path(Guide.releases.first), count: 0
    assert_select "footer a[href=?]", guides_path
    assert_includes ld_types, "WebApplication"
    assert_select "link[rel=manifest]"
  end

  test "sitemap lists the home page, the guides, the developer pages and the legal pages" do
    get sitemap_path(format: :xml)
    assert_response :success
    locs = Nokogiri::XML(response.body).remove_namespaces!.xpath("//loc").map(&:text)
    assert_equal [ root_url, guides_url, *Guide.all.map { |g| guide_url(g) },
      developers_url, *DeveloperPage.all.map { |p| developer_page_url(p) }, terms_url, privacy_url ], locs
  end

  test "robots points at the sitemap, keeps app pages out, leaves sign-in crawlable for its noindex" do
    get "/robots.txt"
    assert_response :success
    assert_includes response.body, "Sitemap: #{sitemap_url(format: :xml)}"
    assert_includes response.body, "Disallow: /settings"
    assert_not_includes response.body, "Disallow: /session\n"
    get new_session_path
    assert_select "meta[name=robots][content=noindex]"
  end

  test "llms.txt summarises the product and links the guides" do
    get "/llms.txt"
    assert_response :success
    assert_equal "text/plain", response.media_type
    Guide.all.each { |guide| assert_includes response.body, guide_url(guide) }
    releases = response.body[response.body.index("## Releases")..response.body.index("## For developers")]
    assert_equal Guide.releases.map { |g| guide_url(g) }, releases.scan(%r{\((http[^)]+)\)}).flatten
    assert_not_includes response.body[0...response.body.index("## Releases")], guide_url(Guide.releases.first)
  end

  test "manifest is installable" do
    get pwa_manifest_path(format: :json)
    assert_response :success
    manifest = JSON.parse(response.body)
    assert_equal "standalone", manifest["display"]
    assert_equal "/", manifest["start_url"]
    sizes = manifest["icons"].map { |i| [ i["sizes"], i["purpose"] ] }
    assert_includes sizes, [ "192x192", "any" ]
    assert_includes sizes, [ "512x512", "any" ]
    assert_includes sizes, [ "512x512", "maskable" ]
    (manifest["icons"] + manifest["shortcuts"].flat_map { |s| s["icons"] }).each do |icon|
      assert Rails.public_path.join(icon["src"].delete_prefix("/")).exist?, "missing #{icon["src"]}"
    end
    assert_equal "/share-receipt", manifest.dig("share_target", "action")
  end

  test "service worker is served and falls back to the offline page" do
    get pwa_service_worker_path(format: :js)
    assert_response :success
    assert_includes response.body, "/offline.html"
    assert Rails.public_path.join("offline.html").exist?
  end

  test "public pages accept older browsers" do
    get guides_path, headers: { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 15_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.0 Mobile/15E148 Safari/604.1" }
    assert_response :success
  end

  private
    def ld_graph
      css_select("script[type='application/ld+json']").flat_map do |script|
        data = JSON.parse(script.text)
        data["@graph"] || [ data ]
      end
    end

    def ld_types = ld_graph.map { |node| node["@type"] }
end
