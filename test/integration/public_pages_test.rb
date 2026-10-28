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
      assert_equal %w[Organization WebSite BreadcrumbList Article FAQPage].sort, ld_types.sort, guide.slug
      faq = ld_graph.find { |node| node["@type"] == "FAQPage" }
      assert_equal guide.faq.map(&:q), faq["mainEntity"].map { |q| q["name"] }
    end
  end

  test "unknown guide is a 404" do
    get guide_path("no-such-guide")
    assert_response :not_found
  end

  test "landing links to the guides and carries app structured data" do
    get root_path
    assert_select ".read a[href^='/guides/']", 3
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
