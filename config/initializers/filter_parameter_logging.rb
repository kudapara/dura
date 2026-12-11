# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
#
# The same list masks ActiveRecord #inspect output and SQL bind values in
# debug logs (ActiveRecord::Base.filter_attributes).
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,

  # Household money: what a family has, spends and saves (security F-1).
  # Symbols match as substrings: :amount covers amount and amount_cents,
  # :_cents covers every *_cents field, :goal covers goal, goal_cents and
  # goal_name. `cash` is anchored so cash_envelope_id and the cash_in wrapper
  # (whose ids help when debugging) stay readable; its money fields are
  # filtered one by one.
  :amount, :_cents, :principal, :electronic, /\Acash\z/i, :splits, :repayments, :rate, :counted, :monthly_budget, :goal,

  # Free text people write about their money: entry notes, cash-count
  # reasons, coach questions, receipt lines and merchants.
  :note, :reason, :purpose, :content, :message, :lines, :merchant,

  # Mukando: the loan charge a keeper sets, and custody labels (they may end
  # in the last four digits of an account, C-8).
  :charge, /\Alabel\z/i,

  # Stored API responses replay whole entries, notes included (F-2).
  :response_body,

  # Web push: the endpoint is a capability URL for one device, and its keys
  # are that device's secret half of the encryption.
  :endpoint, :p256dh, :auth
]
