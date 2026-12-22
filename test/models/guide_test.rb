require "test_helper"

class GuideTest < ActiveSupport::TestCase
  test "thirty-seven guides, unique slugs, each with a body partial" do
    assert_equal 37, Guide.all.size
    assert_equal Guide.all.map(&:slug).uniq, Guide.all.map(&:slug)
    Guide.all.each { |guide| assert guide.source.present?, guide.slug }
  end

  test "metadata fits search snippets" do
    Guide.all.each do |guide|
      assert_operator guide.seo_title.length, :<=, 60, guide.slug
      assert_includes 120..160, guide.description.length, guide.slug
      assert_includes Guide::CATEGORIES, guide.category
    end
  end

  test "FAQ in guides.yml matches the FAQ section in the article" do
    Guide.all.each do |guide|
      if guide.faq.empty?
        assert_not_includes guide.source, 'id="faq"', guide.slug
        next
      end
      faq_html = guide.source[guide.source.index('id="faq"')..]
      questions = faq_html.scan(%r{<h3>(.*?)</h3>}m).flatten.map { |q| CGI.unescapeHTML(q.gsub(/<[^>]+>/, "")).squish }
      assert_equal guide.faq.map(&:q), questions, guide.slug
    end
  end

  test "internal links point at real guides, developer pages, legal pages or sign-up" do
    slugs = Guide.all.map(&:slug)
    fixed = %w[/registration/new /guides /developers /developers/agent.md /terms /privacy]
    Guide.all.each do |guide|
      guide.source.scan(/href="([^"]+)"/).flatten.each do |href|
        ok = fixed.include?(href) || href.start_with?("#") ||
          (href.start_with?("/guides/") && slugs.include?(href.delete_prefix("/guides/"))) ||
          (href.start_with?("/developers/") && DeveloperPage.all.map(&:slug).include?(href.delete_prefix("/developers/")))
        assert ok, "#{guide.slug} links to #{href}"
      end
    end
  end

  test "images in the guides exist and carry alt text" do
    Guide.all.each do |guide|
      guide.source.scan(/<img [^>]+>/).each do |img|
        src = img[/src="([^"]+)"/, 1]
        assert Rails.public_path.join(src.delete_prefix("/")).file?, "#{guide.slug}: missing #{src}"
        assert_match(/alt="[^"]{10,}"/, img, "#{guide.slug}: #{src} needs alt text")
      end
    end
  end

  test "releases: newest first after the reading-order guides, with previous and next" do
    releases = Guide.releases
    slugs = releases.map(&:slug)
    assert_equal 32, releases.size
    assert_equal releases.map(&:published).sort.reverse, releases.map(&:published)
    assert_equal "more-notifications-dates-groups-and-the-coach", slugs.first
    assert_equal "notifications-know-when-money-moves", slugs.second
    assert_equal "what-we-buy-item-by-item", slugs.third
    assert_equal "investments-a-stand-a-car-shares", slugs.fourth
    assert_equal "dura-has-a-new-look", slugs.fifth
    assert_equal "getting-around-dura-the-tab-bar-plan-and-money", slugs[5]
    assert_equal "record-a-spend-cash-in-and-move-in-one-sheet", slugs[6]
    assert_equal "sound-and-motion-in-dura", slugs[7]
    assert_equal "zig-rand-and-us-dollars-in-one-household", slugs[8]
    assert_equal "upload-receipts-from-your-phone-or-computer", slugs[13]
    assert_equal %w[monthly-and-yearly-recap savings-goals-with-a-date expected-income-and-payday-plan bill-reminders-and-calendar-feed bills-with-due-dates notes-on-moves-and-long-rows], slugs[14, 6]
    assert_equal "dura-1-0-your-households-cash-table", slugs.last
    assert_equal Guide.all.reject(&:release?).map(&:slug) + slugs, Guide.all.map(&:slug), "guides keep reading order, releases go last"
    assert_equal [ "Money basics", "Money basics", "Using Dura", "Using Dura", "Make it fun" ], Guide.all.reject(&:release?).map(&:category)

    assert_nil releases.first.next_release
    assert_equal slugs[1], releases.first.previous_release.slug
    assert_equal slugs[0], releases[1].next_release.slug
    assert_equal slugs[2], releases[1].previous_release.slug
    assert_nil releases.last.previous_release
    assert_nil Guide.find("make-budgeting-fun").previous_release
    assert_nil Guide.find("make-budgeting-fun").next_release
  end

  test "releases on the same date: the one further down guides.yml is the newer, so links stay stable" do
    slugs = Guide.releases.map(&:slug)
    assert_equal %w[dura-has-a-new-look getting-around-dura-the-tab-bar-plan-and-money record-a-spend-cash-in-and-move-in-one-sheet sound-and-motion-in-dura], slugs[4, 4], "same date: the one further down guides.yml is newer"
    assert_equal %w[mukando-your-savings-group-on-the-record household-loans-from-the-piggy], slugs[21, 2]
    assert_equal Guide.find(slugs[21]).published, Guide.find(slugs[22]).published
    assert_equal %w[dura-news-controls-and-closing-your-account your-privacy-consent-ai-controls-terms-and-privacy], slugs[23, 2]
    nine, eight = Guide.find(slugs[23]), Guide.find(slugs[24])
    assert_equal nine.published, eight.published
    assert_equal slugs[22], nine.next_release.slug
    assert_equal eight.slug, nine.previous_release.slug
    assert_equal nine.slug, eight.next_release.slug
    assert_equal "arrange-your-table-styles-order-and-groups", eight.previous_release.slug

    release = ->(slug, day) { Guide.new(slug: slug, title: slug, seo_title: slug, description: slug, category: Guide::RELEASES, summary: slug, published: Date.new(2026, 11, day)) }
    guide = Guide.new(slug: "g", title: "G", seo_title: "G", description: "G", category: "Using Dura", summary: "G", published: Date.new(2026, 10, 1))
    file_order = [ release.("a", 1), release.("b", 2), guide, release.("c", 2), release.("d", 2), release.("e", 3) ]
    assert_equal %w[g e d c b a], Guide.arrange(file_order).map(&:slug)
    assert_equal %w[g e d c b a], Guide.arrange(file_order).map(&:slug), "same answer every time"
  end

  test "release articles have the standard sections and are never suggested as related reading" do
    Guide.releases.each do |release|
      assert_equal %w[whats-new how-to-use-it good-to-know go-deeper], release.headings.map(&:id).first(4), release.slug
      assert_operator release.source.scan(%r{href="/(guides|developers|terms|privacy)}).size, :>=, 2, "#{release.slug} links deeper"
    end
    Guide.all.each { |guide| assert guide.related.none?(&:release?), guide.slug }
  end

  # N20 / Legal L-M1e: release 10 tells people the Privacy Notice is now
  # version 1.1, links it, and says nobody is asked to agree again.
  test "release 10 announces Privacy Notice version 1.1 without asking anyone again" do
    ten = Guide.find("household-loans-from-the-piggy")
    assert_equal "Household loans from the piggy", ten.title
    assert_includes ten.text, "The Privacy Notice is now version 1.1"
    assert_includes ten.text, "Nobody is asked to agree again"
    assert_includes ten.source, 'href="/privacy"'
    assert_equal "dura-news-controls-and-closing-your-account", ten.previous_release.slug
  end

  # Kuda (2026-12-20): the "What we buy" release announces Privacy 1.6 (the
  # coach may use any household record) and says nobody is asked again.
  test "the What we buy release announces Privacy Notice version 1.6 without asking anyone again" do
    release = Guide.find("what-we-buy-item-by-item")
    assert_includes release.text, "Privacy Notice is now version 1.6"
    assert_includes release.text, "Nobody is asked to agree again"
    assert_includes release.source, 'href="/privacy"'
  end

  # Kuda (2026-12-21): the notifications release announces Privacy 1.7 (the
  # notifications list and what Dura can push) and says nobody is asked again.
  test "the notifications release announces Privacy Notice version 1.7 without asking anyone again" do
    release = Guide.find("notifications-know-when-money-moves")
    assert_includes release.text, "Privacy Notice is now version 1.7"
    assert_includes release.text, "Nobody is asked to agree again"
    assert_includes release.source, 'href="/privacy"'
  end

  # Kuda (2026-12-22): the second notifications release announces Privacy 1.8
  # (dates, savings groups, the coach, account and security notices).
  test "the second notifications release announces the current Privacy Notice without asking anyone again" do
    release = Guide.find("more-notifications-dates-groups-and-the-coach")
    assert_includes release.text, "Privacy Notice is now version #{Consent::PRIVACY_VERSION}"
    assert_includes release.text, "Nobody is asked to agree again"
    assert_includes release.text, "never shows an amount"
    assert_includes release.source, 'href="/privacy"'
  end

  # M16 / Legal rulings 5.2 and 6: release 11 announces Privacy 1.2 and Terms
  # 1.1, links both, says nobody is asked again, and mentions dura mukando.
  test "release 11 announces savings groups, Privacy 1.2 and Terms 1.1 without asking anyone again" do
    eleven = Guide.find("mukando-your-savings-group-on-the-record")
    assert_equal "Mukando: your savings group, on the record", eleven.title
    assert_includes eleven.text, "The Privacy Notice is now version 1.2 and the Terms of Use version 1.1"
    assert_includes eleven.text, "Nobody is asked to agree again"
    assert_includes eleven.text, "Dura only keeps your group's records. Your money stays with your members: Dura never holds or moves it."
    assert_includes eleven.source, "<code>dura mukando</code>"
    assert_includes eleven.source, 'href="/privacy"'
    assert_includes eleven.source, 'href="/terms"'
    assert_equal "household-loans-from-the-piggy", eleven.previous_release.slug
  end

  test "faq is optional" do
    guide = Guide.new(slug: "x", title: "X", seo_title: "X", description: "X", category: Guide::RELEASES, summary: "X", published: Date.new(2026, 10, 1))
    assert_equal [], guide.faq
    assert guide.release?
  end

  test "no em or en dashes in the copy" do
    Guide.all.each { |guide| assert_no_match(/[\u2013\u2014]/, guide.source + guide.description, guide.slug) }
  end

  test "headings feed the table of contents" do
    guide = Guide.find("getting-started-with-dura")
    assert_equal "Frequently asked questions", guide.headings.last.text
    assert_operator guide.reading_minutes, :>=, 4
  end
end
