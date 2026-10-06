require "test_helper"

class GuideTest < ActiveSupport::TestCase
  test "five guides, unique slugs, each with a body partial" do
    assert_equal 5, Guide.all.size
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
      faq_html = guide.source[guide.source.index('id="faq"')..]
      questions = faq_html.scan(%r{<h3>(.*?)</h3>}m).flatten.map { |q| CGI.unescapeHTML(q.gsub(/<[^>]+>/, "")).squish }
      assert_equal guide.faq.map(&:q), questions, guide.slug
    end
  end

  test "internal links point at real guides or sign-up" do
    slugs = Guide.all.map(&:slug)
    Guide.all.each do |guide|
      guide.source.scan(/href="([^"]+)"/).flatten.each do |href|
        ok = href == "/registration/new" || slugs.include?(href.delete_prefix("/guides/"))
        assert ok, "#{guide.slug} links to #{href}"
      end
    end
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
