module Users
  # Account closure (Legal E-6; Privacy Notice sections 3 and 8; Terms 10.1).
  #
  # Asking: Settings > "Close my account" and Settings > "Your agreement" >
  # "Withdraw my agreement" both end in Closure.request!, which withdraws the
  # core consent (Consents::Withdraw: account disabled, every device and API
  # token signed out, Muchiround Visa unlinked, closure_requested_at set).
  # An email request to
  # privacy@ goes through the same call from a console:
  #
  #   bin/rails runner 'Users::Closure.request!(User.find(ID))'
  #
  # Closing: Users::CloseAccountsJob (hourly, config/recurring.yml) runs
  # Closure.close! for every account whose request is CLOSE_AFTER old. That is
  # 29 days, so the hourly job has a day of retries and still keeps the
  # notice's "within 30 days". close!:
  #
  #   1. Shared households where the person is the only owner and others remain
  #      pass to the longest-standing other member. request! refuses this case
  #      (the owner transfers first); this is the backstop for requests that
  #      came another way, so a closure is never stuck past 30 days.
  #   2. Households where they are the only member, and their private pocket,
  #      are deleted with their files (Households::DestroyJob).
  #   3. In every household that still holds records they made (current or
  #      past membership), those records are re-pointed to a "former member"
  #      stand-in for that household: a user row with their first name and no
  #      way to sign in (users.former_member_of_id). The books don't change, so
  #      they still balance, and the other members still see who recorded what
  #      by first name, as the notice promises. The stand-in goes when the
  #      household is deleted (ON DELETE CASCADE).
  #   4. Their address is cut out of the text of receipts they emailed in.
  #   5. Mukando (Mukando::Closure): her member rows are pseudonymised
  #      ("Former member 3"), keeping the groups' books whole; a group with no
  #      one else in it is deleted; a keeper role passes on (request! asks the
  #      keeper to hand it over first).
  #   6. Memberships, sessions and API tokens, invitations they sent and
  #      invitations addressed to them are deleted, then the user row (coach
  #      messages, weekly-digest and idempotency rows go with it by FK).
  #
  # Consent rows are kept: section 8 keeps agreement records up to 3 years,
  # so we can show we had the agreement. They hold the user id, kind, version,
  # times, IP and browser, never the email address. purge_expired_consents!
  # deletes a closed account's rows CONSENT_RETENTION after its last one.
  class Closure
    CLOSE_AFTER = 29.days
    CONSENT_RETENTION = 3.years
    FORMER_MEMBER_DOMAIN = "former-members.dura.invalid".freeze
    # Every column that names who made or holds a household record. Their FKs
    # don't cascade, so a column missing here fails the closure. Loans keep
    # their borrower, requester and approver as the stand-in (N12, N18).
    REFERENCES = [
      [ "Entry", :created_by_id ],
      [ "Entry", :attributed_to_id ],
      [ "EntryNoteEdit", :user_id ],
      [ "CashCount", :counted_by_id ],
      [ "ReceiptScan", :user_id ],
      [ "AllowanceTransfer", :created_by_id ],
      [ "Loan", :requested_by_id ],
      [ "Loan", :borrower_id ],
      [ "Loan", :decided_by_id ],
      [ "LoanEvent", :actor_id ],
      [ "Bill", :created_by_id ],
      [ "ExpectedIncome", :created_by_id ],
      [ "Debt", :created_by_id ],
      [ "DebtEvent", :actor_id ],
      [ "GroceryList", :created_by_id ],
      [ "GroceryItem", :added_by_id ],
      [ "GroceryItem", :claimed_by_id ],
      [ "GroceryItem", :ticked_by_id ]
    ].freeze

    # An owner asked to close while a shared household still needs them.
    class OwnerMustTransfer < StandardError
      attr_reader :households

      def initialize(households, message = nil)
        @households = households
        super(message || "Make another member the owner of #{households.map(&:name).to_sentence} first.")
      end
    end

    # The keeper of a mukando group that still has other members asked to
    # close: she hands the role over first (M12). A subclass, so every
    # "Close my account" path that shows OwnerMustTransfer shows this too.
    class KeeperMustHandOver < OwnerMustTransfer
      def initialize(groups)
        super(groups, "Hand the keeper role of #{groups.map(&:name).to_sentence} to another member first.")
      end
    end

    # Accounts waiting to be closed. Former-member stand-ins never ask.
    def self.pending = User.where.not(closure_requested_at: nil).where(former_member_of_id: nil)

    def self.due(now = Time.current) = pending.where(closure_requested_at: ..(now - CLOSE_AFTER))

    def self.due_at(user) = user.closure_requested_at + CLOSE_AFTER

    # Shared households where this person is the only owner and someone else
    # is still a member: closing would leave them without an owner.
    def self.ownership_blockers(user)
      user.households.shared.order(:id).select do |household|
        others = household.memberships.where.not(user_id: user.id)
        others.exists? && !others.owners.exists? && household.owner?(user)
      end
    end

    # Households (pocket aside) deleted with the account: nobody else is in them.
    def self.sole_member_households(user)
      user.households.shared.order(:id).reject { |h| h.memberships.where.not(user_id: user.id).exists? }
    end

    # The "Close my account" button and core withdrawal both come here.
    def self.request!(user, ip: nil, user_agent: nil, now: Time.current)
      blockers = ownership_blockers(user)
      raise OwnerMustTransfer, blockers if blockers.any?
      keeping = Mukando::Closure.keeper_blockers(user)
      raise KeeperMustHandOver, keeping if keeping.any?
      result = Consents::Withdraw.call(user: user, kind: :core, ip: ip, user_agent: user_agent, now: now)
      # C-6: withdrawing core consent withdraws every group consent too.
      Mukando::Member.active.where(user_id: user.id).find_each { Mukando::Withdraw.call(member: it, now: now) }
      result
    end

    def self.close!(user, now: Time.current) = new(user, now:).close!

    # Agreement records of closed accounts, CONSENT_RETENTION after their last row.
    def self.purge_expired_consents!(now: Time.current)
      expired = Consent.where.not(user_id: User.select(:id)).group(:user_id)
        .having("MAX(created_at) < ?", now - CONSENT_RETENTION).select(:user_id)
      Consent.where(user_id: expired).delete_all
    end

    def initialize(user, now: Time.current)
      @user, @now = user, now
    end

    # Returns a summary hash (ids and counts only: it is logged).
    def close!
      raise ArgumentError, "user #{@user.id} has not asked to close" if @user.closure_requested_at.nil?
      raise ArgumentError, "user #{@user.id} is a former-member stand-in" if @user.former_member_of_id

      passed = pass_ownership!
      deleted = (self.class.sole_member_households(@user) + [ @user.pocket ]).compact
      deleted.each { |household| Households::DestroyJob.perform_now(household.id) }

      stand_ins, mukando = User.transaction do
        User.where(id: @user.id).lock.pick(:id) or raise ActiveRecord::RecordNotFound
        scrub_receipt_emails!
        cancel_loan_requests!
        made = repoint_records!
        mukando = Mukando::Closure.close!(@user, now: @now)
        Invitation.where(invited_by_id: @user.id).or(Invitation.where(email: @user.email_address)).delete_all
        Session.where(user_id: @user.id).delete_all
        Membership.where(user_id: @user.id).delete_all
        User.where(id: @user.id).delete_all
        [ made, mukando ]
      end

      summary = { user_id: @user.id, households_deleted: deleted.size, ownership_passed: passed.size,
                  former_member_households: stand_ins, **mukando }
      Rails.logger.info({ event: "account.closed", **summary }.to_json)
      summary
    end

    private
      def pass_ownership!
        self.class.ownership_blockers(@user).each do |household|
          heir = household.memberships.where.not(user_id: @user.id).order(:created_at, :id).first
          heir.update!(role: "owner")
          Rails.logger.info({ event: "account.closure.ownership_passed", user_id: @user.id,
                              household_id: household.id, to_user_id: heir.user_id }.to_json)
        end
      end

      def repoint_records!
        household_ids = REFERENCES.flat_map { |model, column| model.constantize.where(column => @user.id).distinct.pluck(:household_id) }.uniq.sort
        household_ids.each do |household_id|
          stand_in = former_member_for(household_id)
          REFERENCES.each do |model, column|
            model.constantize.where(household_id: household_id, column => @user.id).update_all(column => stand_in.id)
          end
        end
        household_ids.size
      end

      def former_member_for(household_id)
        User.create!(first_name: @user.first_name.presence || "Former member", former_member_of_id: household_id,
          email_address: "former-#{SecureRandom.hex(12)}@#{FORMER_MEMBER_DOMAIN}",
          password: SecureRandom.base58(32), disabled_at: @now,
          weekly_digest_opted_out_at: @now, news_opted_out_at: @now)
      end

      # A request nobody approved yet goes with the person who asked. Open
      # loans stay: the household keeps them under the stand-in.
      def cancel_loan_requests!
        Loan.pending.where(requested_by_id: @user.id).find_each do |loan|
          loan.update!(status: "cancelled", cancelled_at: @now)
          loan.events.create!(household_id: loan.household_id, actor_id: @user.id, kind: "cancelled")
        end
      end

      # Emailed-in receipts keep their text for the household, minus the
      # sender's address (forwarded headers carry it). Encrypted column, so Ruby.
      def scrub_receipt_emails!
        pattern = /#{Regexp.escape(@user.email_address)}/i
        ReceiptScan.where(user_id: @user.id).where.not(email_text: nil).find_each do |scan|
          next unless scan.email_text.match?(pattern)
          scan.email_text = scan.email_text.gsub(pattern, "[address removed]")
          scan.save!(validate: false, touch: false)
        end
      end
  end
end
