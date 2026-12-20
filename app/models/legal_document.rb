# The public Terms of Use (/terms) and Privacy Notice (/privacy).
#
# The words live in config/legal/<slug>.md, pasted exactly from Legal's v1.1
# (legal/deliverables/2026-10-28-dura-terms-privacy-v1.md in the company repo,
# sections 3 and 4; not the 4.12 inserts or the section 6 GDPR insert). Change
# nothing in those files without Legal. A wording change is a new version:
# bump the "Version" line in the file and the document's constant in Consent
# (TERMS_VERSION or PRIVACY_VERSION). Whether people are asked to agree again
# is Legal's call (Consent::ACCEPTED_VERSIONS).
#
# The only thing filled in here is the "Last updated" date: the files keep
# Legal's {D Month 2026} placeholder, and each document's last_updated below
# replaces it. Each document has its own date (Legal 4.13 C): the day its
# current version goes live. Terms 1.1 and Privacy 1.2 (savings groups, Legal
# mukando rulings 5.1 and 5.2) go live with the mukando merge. Set both to
# the merge day (Harare time).
class LegalDocument
  DATE_PLACEHOLDER = "{D Month 2026}".freeze

  DOCS = {
    "terms" => { title: "Terms of Use", description: "The agreement between you and Kudapara Pty Ltd for using Dura.",
                 last_updated: "29 October 2026", version: Consent::TERMS_VERSION },
    "privacy" => { title: "Privacy Notice", description: "What Dura collects, why, who sees it, and your rights.",
                   last_updated: "20 December 2026", version: Consent::PRIVACY_VERSION }
  }.freeze

  Heading = Data.define(:id, :text)

  attr_reader :slug, :title, :description, :last_updated, :expected_version

  def self.all = DOCS.keys.map { find(it) }

  def self.find(slug)
    slug = slug.to_s
    raise ActiveRecord::RecordNotFound, "No legal document #{slug}" unless DOCS.key?(slug)
    attrs = DOCS.fetch(slug)
    new(slug, title: attrs[:title], description: attrs[:description], last_updated: attrs[:last_updated], expected_version: attrs[:version])
  end

  def initialize(slug, title:, description:, last_updated:, expected_version:)
    @slug, @title, @description, @last_updated, @expected_version = slug, title, description, last_updated, expected_version
  end

  def to_param = slug

  # The pasted text with the go-live date filled in.
  def source
    File.read(Rails.root.join("config/legal/#{slug}.md")).gsub(DATE_PLACEHOLDER, last_updated)
  end

  # "1.1", read from the "Version 1.1." line so the page and the consent
  # record can be checked against each other (expected_version, which is
  # Consent::TERMS_VERSION or Consent::PRIVACY_VERSION).
  def version = source[/^Version (\d+(?:\.\d+)*)\./, 1]

  # The title and the "Version 1.0. Last updated ..." line, shown as the page
  # header; the rest of the text follows as the body. Together they are the
  # whole file, in order.
  def head_html = Markdown.new(parts.first).to_html
  def body_html = Markdown.new(parts.last).to_html
  def headings = Markdown.new(source).headings
  def text = source

  def parts
    @parts ||= begin
      lines = source.lines
      cut = lines.index { it.start_with?("Version ") } or raise "#{slug}.md has no Version line"
      [ lines[..cut].join, lines[(cut + 1)..].join ]
    end
  end
  private :parts

  # Renders the small markdown subset Legal's text uses: one "# " title,
  # "## " sections, paragraphs, "- " lists (two-space indent nests), pipe
  # tables and **bold**. Email addresses become mailto links. Everything is
  # HTML-escaped first, so the words come through unchanged.
  class Markdown
    include ERB::Util

    def initialize(source)
      @lines = source.lines(chomp: true)
    end

    def headings
      @lines.filter_map { |l| Heading.new(id: anchor(l[3..]), text: l[3..].strip) if l.start_with?("## ") }
    end

    def to_html
      out = []
      i = 0
      while i < @lines.size
        line = @lines[i]
        if line.strip.empty?
          i += 1
        elsif line.start_with?("# ")
          out << %(<h1 id="doc-title">#{inline(line[2..])}</h1>)
          i += 1
        elsif line.start_with?("## ")
          out << %(<h2 id="#{anchor(line[3..])}">#{inline(line[3..])}</h2>)
          i += 1
        elsif line.start_with?("|")
          rows = @lines[i..].take_while { it.start_with?("|") }
          i += rows.size
          out << table(rows)
        elsif list_item?(line)
          items = @lines[i..].take_while { list_item?(it) }
          i += items.size
          out << list(items)
        else
          para = [ line, *@lines[(i + 1)..].take_while { !it.strip.empty? && !block_start?(it) } ]
          i += para.size
          out << "<p>#{para.map { inline(it) }.join(" ")}</p>"
        end
      end
      out.join("\n").html_safe
    end

    private
      def list_item?(line) = line.match?(/\A\s*- /)
      def block_start?(line) = line.start_with?("#", "|") || list_item?(line)

      def anchor(text) = text.strip.sub(/\A(\d+[A-Z]?)\.\s*/, 'section-\1-').parameterize

      def list(items, depth = 0)
        html = +"<ul>"
        i = 0
        while i < items.size
          html << "<li>#{inline(items[i].sub(/\A\s*- /, ""))}"
          i += 1
          children = items[i..].take_while { indent(it) > depth }
          i += children.size
          html << list(children, depth + 2) if children.any?
          html << "</li>"
        end
        html << "</ul>"
      end

      def indent(line) = line[/\A */].size

      def table(rows)
        cells = rows.map { |r| r.strip.delete_prefix("|").delete_suffix("|").split("|").map(&:strip) }
        head, _rule, *body = cells
        +"<table><thead><tr>" + head.map { "<th scope=\"col\">#{inline(it)}</th>" }.join +
          "</tr></thead><tbody>" + body.map { |r| "<tr>" + r.each_with_index.map { |c, n| %(<td data-label="#{h(head[n])}">#{inline(c)}</td>) }.join + "</tr>" }.join +
          "</tbody></table>"
      end

      def inline(text)
        h(text)
          .gsub(/\*\*(.+?)\*\*/, '<strong>\1</strong>')
          .gsub(/\b([a-z]+@muchiround\.com)\b/, '<a href="mailto:\1">\1</a>')
      end
  end
end
