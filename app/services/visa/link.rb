module Visa
  # "Link your Visa" from Settings: the signed-in Dura user proved they own
  # the Visa account by signing into it, so no email match is needed.
  class Link
    def self.call(user:, claims:) = new(user, claims).call

    def initialize(user, claims)
      @user = user
      @sub = claims.to_h.with_indifferent_access[:sub].to_s.strip
    end

    def call
      raise Refused, "Visa didn't say who you are. Please try again." if @sub.blank?
      return @user if @user.visa_sub == @sub
      raise Refused, "Your Dura account is already linked to a different Visa." if @user.visa_sub.present?
      raise Refused, "That Visa is already linked to another Dura account." if User.exists?(visa_sub: @sub)

      @user.update!(visa_sub: @sub)
      VisaMailer.linked(@user).deliver_later
      @user
    rescue ActiveRecord::RecordNotUnique
      raise Refused, "That Visa is already linked to another Dura account."
    end
  end
end
