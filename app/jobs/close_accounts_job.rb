# Closes accounts whose closure was asked for Users::Closure::CLOSE_AFTER ago
# (Legal E-6: within 30 days), then deletes agreement records of closed
# accounts that are past their 3-year retention. Hourly from
# config/recurring.yml. One account failing doesn't stop the others; it is
# reported and retried on the next run.
class CloseAccountsJob < ApplicationJob
  queue_as :default

  def perform(now: Time.current)
    closed = Users::Closure.due(now).order(:closure_requested_at, :id).count do |user|
      Users::Closure.close!(user, now: now)
      true
    rescue StandardError => e
      Rails.logger.error({ event: "account.closure_failed", user_id: user.id, error: e.class.name }.to_json)
      Rails.error.report(e, context: { user_id: user.id }, handled: true)
      false
    end
    purged = Users::Closure.purge_expired_consents!(now: now)
    Rails.logger.info({ event: "accounts.closures_run", closed: closed, consent_rows_purged: purged }.to_json)
    closed
  end
end
