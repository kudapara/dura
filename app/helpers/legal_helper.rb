module LegalHelper
  # /terms or /privacy as a full URL, for the sitemap, canonical and llms.txt.
  def legal_document_url(document) = public_send(:"#{document.slug}_url")
end
