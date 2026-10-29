require "test_helper"
require "net/imap"

class Receipts::FetchMailJobTest < ActiveJob::TestCase
  # Minimal stand-in for Net::IMAP: two folders, records deletions.
  class FakeImap
    Msg = Struct.new(:attr)
    attr_reader :deleted, :expunged, :logged_in

    def initialize(folders) = (@folders, @deleted, @expunged = folders, [], [])
    def login(user, _pw) = @logged_in = user
    def select(folder)
      raise Net::IMAP::NoResponseError, Net::IMAP::TaggedResponse.new("A1", "NO", Net::IMAP::ResponseText.new(nil, "no such folder"), "") unless @folders.key?(folder)
      @current = folder
    end
    def uid_search(_) = @folders[@current].keys - @deleted.filter_map { |f, u| u if f == @current }
    def uid_fetch(uid, item)
      raw = @folders[@current][uid]
      [ Msg.new(item == "RFC822.SIZE" ? { "RFC822.SIZE" => raw.bytesize } : { "BODY[]" => raw }) ]
    end
    def uid_store(uid, *) = @deleted << [ @current, uid ]
    def expunge = @expunged << @current
    def logout = nil
    def disconnect = nil
  end

  # Fixed Date: Mail stamps the current time otherwise, so the "seen twice"
  # copy built a second later has a different checksum and is stored again.
  def raw(to, id)
    Mail.new(from: "a@example.org", to: to, subject: "r", body: "Bread 1.20", message_id: "<#{id}@example.org>",
      date: Time.utc(2026, 10, 1, 9)).to_s
  end

  def with_env(vars)
    old = vars.keys.to_h { |k| [ k, ENV[k] ] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    old.each { |k, v| ENV[k] = v }
  end

  def with_imap(fake)
    original = Net::IMAP.method(:new)
    Net::IMAP.define_singleton_method(:new) { |*, **| fake }
    yield
  ensure
    Net::IMAP.define_singleton_method(:new, original)
  end

  test "drains INBOX and Junk into Action Mailbox and deletes only what was stored" do
    household = create_household
    address = household.memberships.first.receipt_email_address
    fake = FakeImap.new("INBOX" => { 1 => raw(address, "one") }, "Junk Mail" => { 7 => raw(address, "two") })
    missing_junk = FakeImap.new("INBOX" => {})
    env = { "RECEIPTS_IMAP_HOST" => "mail", "RECEIPTS_IMAP_USERNAME" => "receipts@x", "RECEIPTS_IMAP_PASSWORD" => "pw" }

    with_env(env) { with_imap(fake) { Receipts::FetchMailJob.perform_now } }

    assert_equal 2, ActionMailbox::InboundEmail.count
    assert_equal [ [ "INBOX", 1 ], [ "Junk Mail", 7 ] ], fake.deleted
    assert_equal [ "INBOX", "Junk Mail" ], fake.expunged

    # A message seen twice (job overlap) is stored once and still cleared.
    again = FakeImap.new("INBOX" => { 2 => raw(address, "one") })
    with_env(env) { with_imap(again) { Receipts::FetchMailJob.perform_now } }
    assert_equal 2, ActionMailbox::InboundEmail.count
    assert_equal [ [ "INBOX", 2 ] ], again.deleted

    # A server without a Junk folder is fine.
    with_env(env) { with_imap(missing_junk) { assert_nothing_raised { Receipts::FetchMailJob.perform_now } } }
  end

  test "does nothing without IMAP settings" do
    with_env("RECEIPTS_IMAP_HOST" => nil) do
      with_imap(Object.new) { assert_nothing_raised { Receipts::FetchMailJob.perform_now } }
    end
  end
end
