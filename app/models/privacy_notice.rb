# The in-app notice that the Privacy Notice changed (Legal D2: a notice, not
# a block; nobody is asked to agree again, old grants stay valid). It shows on
# the table until the person dismisses it, once per version, and links to
# /privacy. Same in-app pattern as AiNotice and LoanNotice, but per person
# (a notice version is not a household fact).
module PrivacyNotice
  module_function

  def pending?(user, version = Consent::PRIVACY_VERSION)
    user.present? && user.privacy_notice_seen_version != version
  end

  def dismiss!(user, version = Consent::PRIVACY_VERSION)
    user.update!(privacy_notice_seen_version: version)
  end
end
