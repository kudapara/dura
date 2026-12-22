module Notifications
  # A security notice about the person's own account: it has no household.
  class PersonKind < SecurityKind
    self.scope = :person

    def self.recipients(subject:, household:, actor:) = [ subject.is_a?(User) ? subject : subject.user ].compact

    def entitled? = true
    def membership = nil
    def place = nil
  end
end
