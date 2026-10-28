require "test_helper"
require "rake"

# Security E-2 (runbook F-2): stored Idempotency-Key answers carry decrypted
# entry notes, so they are encrypted at rest, purged when they expire and
# deleted with the household or user they belong to.
class IdempotencyAtRestTest < ActionDispatch::IntegrationTest
  NOTE = "Pharmacy for Tendai's inhaler"

  setup do
    @household = create_household(name: "Kitchen")
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    @token = Session.issue_token!(user: @user, name: "Test agent").token
  end

  def spend!(key, amount: "7", note: NOTE)
    post "/api/v1/households/#{@household.id}/spends",
      params: { envelope_id: @groceries.id, amount: amount, note: note },
      headers: { "Authorization" => "Bearer #{@token}", "Idempotency-Key" => key }, as: :json
    response
  end

  def raw_body(key)
    IdempotencyKey.connection.select_value(
      IdempotencyKey.where(key: key).select(:response_body).to_sql
    )
  end

  # A row as the pre-E-2 code wrote it: the JSON answer in plaintext.
  def legacy_row!(key, body, created_at: Time.current)
    row = IdempotencyKey.create!(user: @user, key: key, fingerprint: "legacy-#{key}")
    IdempotencyKey.where(id: row.id).update_all([ "response_status = 201, response_body = ?, created_at = ?", body.to_json, created_at ])
    row
  end

  test "the stored answer is ciphertext in the column, and a retry replays the original answer" do
    first = spend!("receipt-1").parsed_body
    assert_response :created
    assert_equal NOTE, first.dig("data", "entry", "note")

    raw = raw_body("receipt-1")
    assert ActiveRecord::Encryption.encryptor.encrypted?(raw), "response_body must be stored encrypted"
    assert_not_includes raw, "inhaler"
    assert_not_includes raw, "amount_cents"
    assert_equal @household.id, IdempotencyKey.find_by!(key: "receipt-1").household_id

    second = spend!("receipt-1")
    assert_response :created
    assert_equal "true", second.headers["Idempotent-Replayed"]
    assert_equal first, second.parsed_body
    assert_equal 4_300, @groceries.reload.balance_cents, "the retry must not spend twice"
  end

  test "a row stored in plaintext before E-2 still replays, and encrypting it keeps the answer" do
    first = spend!("receipt-2").parsed_body
    row = IdempotencyKey.find_by!(key: "receipt-2")
    IdempotencyKey.where(id: row.id).update_all([ "response_body = ?", first.to_json ])
    assert row.reload.legacy_plaintext?

    assert_equal first, spend!("receipt-2").parsed_body
    assert_equal "true", response.headers["Idempotent-Replayed"]

    assert row.encrypt_legacy_response!
    assert ActiveRecord::Encryption.encryptor.encrypted?(raw_body("receipt-2"))
    assert_not row.reload.legacy_plaintext?
    assert_not row.encrypt_legacy_response!, "already encrypted: nothing to do"
    assert_equal first, spend!("receipt-2").parsed_body
    assert_equal 4_300, @groceries.reload.balance_cents
  end

  test "the purge job deletes expired rows only" do
    spend!("fresh")
    spend!("stale", amount: "1")
    IdempotencyKey.where(key: "stale").update_all(created_at: (IdempotencyKey::TTL + 1.minute).ago)
    spend!("almost", amount: "2")
    IdempotencyKey.where(key: "almost").update_all(created_at: (IdempotencyKey::TTL - 1.minute).ago)

    assert_equal 1, PurgeExpiredIdempotencyKeysJob.perform_now
    assert_equal %w[almost fresh], IdempotencyKey.order(:key).pluck(:key)
  end

  test "the purge job is scheduled hourly in production" do
    recurring = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml"))
    task = recurring.dig("production", "purge_expired_idempotency_keys")
    assert_equal "PurgeExpiredIdempotencyKeysJob", task["class"]
    assert_match(/every hour/, task["schedule"])
  end

  test "deleting the household deletes its stored answers; other households' stay" do
    spend!("mine")
    other = create_household(user: @user, name: "Gogo's")
    other_key = IdempotencyKey.create!(user: @user, household: other, key: "theirs", fingerprint: "x")

    Households::DestroyJob.perform_now(@household.id)

    assert_not IdempotencyKey.exists?(key: "mine")
    assert IdempotencyKey.exists?(other_key.id)
  end

  test "deleting the user deletes every stored answer they own" do
    spend!("mine")
    IdempotencyKey.create!(user: @user, key: "no-household", fingerprint: "x")
    Session.where(user: @user).delete_all
    Membership.where(user: @user).delete_all
    Household.where(id: @household.id).delete_all

    User.where(id: @user.id).delete_all

    assert_equal 0, IdempotencyKey.where(user_id: @user.id).count
  end

  test "rake idempotency:purge_and_encrypt is a dry run unless APPLY=1" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("idempotency:purge_and_encrypt")
    task = Rake::Task["idempotency:purge_and_encrypt"]
    legacy_row!("old", { "data" => { "note" => NOTE } }, created_at: 2.days.ago)
    live = legacy_row!("live", { "data" => { "note" => NOTE } })
    spend!("encrypted")

    out, = capture_io { task.reenable; task.invoke }
    assert_match "DRY RUN: 1 expired row(s) to delete, 1 live plaintext row(s) to encrypt, 3 row(s) in total", out
    assert_equal 3, IdempotencyKey.count
    assert live.reload.legacy_plaintext?

    ENV["APPLY"] = "1"
    out, = capture_io { task.reenable; task.invoke }
    assert_match "deleted 1, encrypted 1, 2 row(s) left", out
    assert_not IdempotencyKey.exists?(key: "old")
    assert_not live.reload.legacy_plaintext?
    assert_equal({ "data" => { "note" => NOTE } }, live.replay_body)
    assert_not_includes raw_body("live"), "inhaler"

    out, = capture_io { task.reenable; task.invoke }
    assert_match "deleted 0, encrypted 0, 2 row(s) left", out
  ensure
    ENV.delete("APPLY")
  end
end
