module Mukando
  # C-4: the person invited says "Not now" on the invite link, and the
  # invite (her email) is deleted at once. No sign-in needed: the link is
  # the proof it was sent to her.
  class DeclineInvite
    def self.call(token:)
      Invite.where(token: token.to_s).delete_all.positive?
    end
  end
end
