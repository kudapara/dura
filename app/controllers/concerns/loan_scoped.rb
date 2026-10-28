# Loans live in real shared households only (N5): no Loans screens in a
# private pocket or the sample household. Loans are always loaded through
# Current.household.loans (tenancy).
module LoanScoped
  extend ActiveSupport::Concern

  included do
    before_action -> { raise ActiveRecord::RecordNotFound unless Current.household&.loans? }
  end

  private
    def whole_number(value)
      value.to_s.strip.match?(/\A\d{1,3}\z/) ? value.to_i : nil
    end

    def date_param(value)
      Date.iso8601(value.to_s) if value.present?
    rescue Date::Error
      nil
    end
end
