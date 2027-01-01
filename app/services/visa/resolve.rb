module Visa
  # Decides what verified Muchiround ID token claims mean for Dura (PRD: Visa owns
  # identity, Dura owns households). It never writes (Legal L2: no silent link):
  #
  #   1. A user already linked to this Visa (visa_sub)          -> :signed_in
  #   2. Visa says the email is verified and a Dura account has
  #      that email: OFFER a link on the link notice             -> :link_offer
  #   3. Otherwise someone new, who sees the link notice before
  #      Dura makes them an account                              -> :new_member
  #
  # Writing happens only in Visa::Link, after "Link my account".
  # An unverified email never links and is never stored: anyone can type any
  # address into a Visa profile. A user who already holds a different
  # visa_sub is never re-linked by email (Legal L7). Disabled users are refused.
  class Resolve
    Result = Data.define(:outcome, :user, :sub, :email, :first_name)

    UNMATCHED = "That Muchiround ID doesn't match a Dura account we can link safely. " \
      "Sign in with your email, then link your Muchiround ID from Settings.".freeze
    LINKED_ELSEWHERE = "The Dura account for this email is linked to a different Muchiround ID.".freeze
    DISABLED = "This Dura account is switched off. Contact support if you think that's a mistake.".freeze

    def self.call(claims) = new(claims).call

    def initialize(claims)
      @claims = claims.to_h.with_indifferent_access
      @sub = @claims[:sub].to_s.strip
    end

    def call
      raise Refused, "Muchiround ID didn't say who you are. Please try again." if @sub.blank?

      if (user = User.find_by(visa_sub: @sub))
        return result(:signed_in, user)
      end

      if email.present? && (user = User.find_by(email_address: email))
        raise Refused, UNMATCHED unless email_verified?
        raise Refused, LINKED_ELSEWHERE if user.visa_sub.present?
        return result(:link_offer, user)
      end

      result(:new_member, nil)
    end

    private
      def result(outcome, user)
        raise Refused, DISABLED if user&.disabled?
        Result.new(outcome: outcome, user: user, sub: @sub, email: verified_email, first_name: first_name)
      end

      def email = @claims[:email].to_s.strip.downcase
      def email_verified? = @claims[:email_verified] == true
      def verified_email = (email if email_verified? && email.present?)

      def first_name
        name = @claims[:given_name].presence || @claims[:name].to_s.split.first.presence || @claims[:username].presence
        name.to_s.strip.first(40).presence || "Friend"
      end
  end
end
