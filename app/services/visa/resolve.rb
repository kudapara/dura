module Visa
  # Turns verified Visa ID-token claims into a Dura user (PRD: Visa owns
  # identity, Dura owns households).
  #
  #   1. A user already linked to this Visa (visa_sub)          -> :existing
  #   2. Visa says the email is verified and a Dura account has
  #      that email: link it and tell them by email              -> :linked
  #   3. Otherwise a new Dura user, who then creates or joins a
  #      household                                               -> :created
  #
  # An unverified email never links and is never stored: anyone can type any
  # address into a Visa profile. Disabled users are refused.
  class Resolve
    Result = Data.define(:user, :outcome) do
      def created? = outcome == :created
    end

    UNMATCHED = "That Visa doesn't match a Dura account we can link safely. " \
      "Sign in with your email, then link your Visa from Settings.".freeze
    DISABLED = "This Dura account is switched off. Contact support if you think that's a mistake.".freeze

    def self.call(claims) = new(claims).call

    def initialize(claims)
      @claims = claims.to_h.with_indifferent_access
      @sub = @claims[:sub].to_s.strip
    end

    def call
      raise Refused, "Visa didn't say who you are. Please try again." if @sub.blank?

      if (user = User.find_by(visa_sub: @sub))
        return result(user, :existing)
      end

      if (user = User.find_by(email_address: email)) && email.present?
        raise Refused, UNMATCHED unless email_verified? && user.visa_sub.nil?
        refuse_disabled!(user)
        user.update!(visa_sub: @sub)
        VisaMailer.linked(user).deliver_later
        return result(user, :linked)
      end

      result(create_user!, :created)
    rescue ActiveRecord::RecordNotUnique
      # Two callbacks for the same Visa raced; the other one won.
      user = User.find_by(visa_sub: @sub) or raise
      result(user, :existing)
    end

    private
      def result(user, outcome)
        refuse_disabled!(user)
        Result.new(user: user, outcome: outcome)
      end

      def refuse_disabled!(user)
        raise Refused, DISABLED if user.disabled?
      end

      def email = @claims[:email].to_s.strip.downcase
      def email_verified? = @claims[:email_verified] == true

      def create_user!
        User.create!(
          visa_sub: @sub,
          email_address: email_verified? && email.present? ? email : User.visa_placeholder_email(@sub),
          first_name: first_name,
          # password_digest is NOT NULL during dual-run; nobody knows this one.
          password: SecureRandom.base58(32)
        )
      end

      def first_name
        name = @claims[:given_name].presence || @claims[:name].to_s.split.first.presence || @claims[:username].presence
        name.to_s.strip.first(40).presence || "Friend"
      end
  end
end
