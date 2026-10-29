module Api
  module V1
    # The group's book (M3) and the keeper's Record actions (K2, R21, M14).
    #
    #   GET  mukando/groups/:id/entries?status=&kind=&cycle=&page=&per_page=
    #   GET  mukando/groups/:id/entries/:eid      one entry with its confirmations
    #   POST mukando/groups/:id/entries           keeper: record (kind=...)
    #   POST mukando/groups/:id/entries/:eid/reverse   keeper: reverse { note }
    #
    # Kinds and their fields (amounts in the group's currency, or *_cents):
    #   contribution   member_id, month, location_id, round_amount, savings_amount
    #                  (both omitted: whatever is still unrecorded for that month)
    #   payout         month, location_id, amount (omitted: the pot left)
    #   loan           member_id, amount, location_id; dry_run=true checks it and
    #                  returns the loan (L-1 lines, APR, P2 warning) unsaved
    #   repayment      loan_id, amount (omitted: everything left), location_id
    #   handover       from_location_id, to_location_id, amount
    #   share_out      member_id, location_id, amount (re-recording a reversed
    #                  share-out line after the cycle closed)
    #   write_off      member_id, note (M19: what she still owes at share-out;
    #                  the members who bear it must agree)
    # All but write_off take occurred_on (YYYY-MM-DD, default today) and note.
    #
    # Nothing is edited in place (R24, D-8): a wrong or disputed entry is
    # reversed and recorded again.
    class MukandoEntriesController < MukandoController
      KINDS = %w[contribution payout loan repayment handover share_out write_off].freeze
      STATUSES = ::Mukando::Entry::STATUSES

      before_action :set_group
      before_action :require_keeper!, only: %i[create reverse]

      def index
        scope = group.entries.newest_first.includes(:cycle, :member, :from_location, :to_location, :recorded_by_member,
          confirmations: :member)
        if (status = params[:status].presence)
          raise Api::BadRequest, "status must be one of #{STATUSES.join(", ")}." unless STATUSES.include?(status)
          scope = scope.where(status: status)
        end
        if (kind = params[:kind].presence)
          raise Api::BadRequest, "kind must be one of #{::Mukando::Entry::KINDS.join(", ")}." unless ::Mukando::Entry::KINDS.include?(kind)
          scope = scope.where(kind: kind)
        end
        scope = scope.where(cycle: group.cycles.where(number: params[:cycle].to_i)) if params[:cycle].present?
        page, per_page = page_params
        total = scope.count
        rows = scope.offset((page - 1) * per_page).limit(per_page).to_a
        render_data(rows.map { serializer.entry(it) }, meta: { page: page, per_page: per_page, total: total })
      end

      def show
        render_data(serializer.entry(group.entries.find(params[:id]), detail: true))
      end

      def create
        kind = params.require(:kind).to_s
        raise Api::BadRequest, "kind must be one of #{KINDS.join(", ")}." unless KINDS.include?(kind)
        return record_loan if kind == "loan"

        entry = send("record_#{kind}")
        render_entry(entry, status: :created)
      end

      def reverse
        entry = group.entries.find(params[:id])
        reversal = ::Mukando::Reverse.call(entry: entry, user: Current.user, note: params[:note])
        render_data({ reversed: serializer.entry(entry.reload, detail: true), reversal: serializer.entry(reversal) })
      end

      private
        def common = { group: group, user: Current.user, occurred_on: date_param(:occurred_on), note: params[:note] }
        def open_cycle! = group.open_cycle || raise(::Mukando::Error, "#{group.name} has no cycle running.")

        def record_contribution
          cycle = open_cycle!
          member_id, month_index = id_param(:member_id), month_index_param(required: true)
          round, savings = cents_param(:round_amount), cents_param(:savings_amount)
          if round.nil? && savings.nil?
            cycle_book = group.book.cycle(cycle)
            round = cycle_book.part_unrecorded_cents(member_id, month_index, :round)
            savings = cycle_book.part_unrecorded_cents(member_id, month_index, :savings)
          end
          ::Mukando::RecordContribution.call(**common, member_id: member_id, month_index: month_index,
            location_id: id_param(:location_id), round_cents: round || 0, savings_cents: savings || 0)
        end

        def record_payout
          month_index = month_index_param(required: true)
          amount = cents_param(:amount) || [ group.book.cycle(open_cycle!).month(month_index).left_cents, 0 ].max
          ::Mukando::RecordPayout.call(**common, month_index: month_index, location_id: id_param(:location_id), amount_cents: amount)
        end

        # dry_run: the same service in a rolled-back transaction, so the
        # answer carries the same refusals and figures, and nothing is saved
        # (the web's "Check the loan" step).
        def record_loan
          attrs = { **common, member_id: id_param(:member_id), principal_cents: require_cents!(:amount), location_id: id_param(:location_id) }
          if ActiveModel::Type::Boolean.new.cast(params[:dry_run])
            data = nil
            ApplicationRecord.transaction do
              data = serializer.loan(::Mukando::RecordLoan.call(**attrs))
              raise ActiveRecord::Rollback
            end
            return render_data({ dry_run: true, loan: data })
          end
          loan = ::Mukando::RecordLoan.call(**attrs)
          render_entry(loan.disbursement, status: :created, extra: { loan: Api::MukandoSerializer.new(group.reload, me).loan(loan.reload) })
        end

        def record_repayment
          loan = group.loans.find(id_param(:loan_id))
          ::Mukando::RecordRepayment.call(**common, loan_id: loan.id, amount_cents: cents_param(:amount) || loan.unrecorded_cents,
            location_id: id_param(:location_id))
        end

        def record_handover
          ::Mukando::RecordHandover.call(**common, from_location_id: id_param(:from_location_id),
            to_location_id: id_param(:to_location_id), amount_cents: require_cents!(:amount))
        end

        def record_share_out
          cycle = group.latest_cycle
          raise ::Mukando::Error, "A share-out line is recorded again only after the share-out is final." unless cycle&.closed? && cycle.share_out
          ::Mukando::RecordShareOut.call(group: group, user: Current.user, cycle: cycle, member_id: id_param(:member_id),
            location_id: id_param(:location_id), amount_cents: require_cents!(:amount), note: params[:note])
        end

        def record_write_off
          ::Mukando::RecordWriteOff.call(group: group, user: Current.user, member_id: id_param(:member_id), note: params[:note])
        end

        def render_entry(entry, status:, extra: {})
          s = Api::MukandoSerializer.new(group.reload, me)
          book = group.book
          entry = group.entries.includes(confirmations: :member).find(entry.id)
          ids = [ entry.from_location_id, entry.to_location_id ].compact
          render_data({ entry: s.entry(entry, detail: true),
                        locations: book.by_location.select { ids.include?(it.first.id) }.map { s.location(it) },
                        pool: s.amount(:total, book.pool_total_cents) }.merge(extra), status: status)
        end
    end
  end
end
