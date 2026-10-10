module Api
  module V1
    # Receipt scanning, the same flow as the app: upload a photo or PDF, the
    # vision model reads it and suggests an envelope per line (status goes
    # reading -> ready), then confirm. Nothing touches the ledger until confirm.
    class ReceiptScansController < HouseholdController
      ACCEPTED = %r{\A(image/[a-z0-9.+-]+|application/pdf)\z}

      before_action :set_scan, only: %i[show confirm destroy]

      def index
        scope = params[:status].present? ? household.receipt_scans.where(status: params[:status]) : household.receipt_scans.to_check
        scans = scope.includes(:items, :spends).newest_first.limit(50)
        render_data(scans.map { |s| serializer.receipt_scan(s) })
      end

      def show
        render_data(serializer.receipt_scan(@scan))
      end

      # multipart/form-data with `image` (photo or PDF).
      def create
        file = params[:image]
        raise Api::BadRequest, "Send the receipt as `image` (multipart/form-data)." unless file.respond_to?(:content_type)
        raise Api::BadRequest, "Receipts must be a photo or a PDF." unless file.content_type.to_s.match?(ACCEPTED)
        if ReceiptScan.limit_reached?(household)
          return render_error(:too_many_requests, "daily_limit", "That's #{ReceiptScan::DAILY_LIMIT} receipts today. Try again tomorrow.")
        end

        scan = household.receipt_scans.new(user: Current.user, source: "camera")
        scan.image.attach(file)
        scan.save!
        Receipts::ReadJob.perform_later(scan.id)
        Receipts::Notifier.new(scan).inbox
        render_data(serializer.receipt_scan(scan), status: :created)
      end

      # { lines: [{ name, amount, envelope_id }], paid_from_envelope_id }
      # Omit `lines` to accept the suggested lines as they are.
      def confirm
        lines = if params[:lines].present?
          Array(params[:lines]).map { |l| l.permit(:name, :amount, :amount_cents, :envelope_id).to_h }.map do |l|
            l["amount"] = Money.to_input(l.delete("amount_cents").to_i) if l.key?("amount_cents")
            l.slice("name", "amount", "envelope_id")
          end
        else
          raise Api::BadRequest, "This receipt is still being read. Try again in a few seconds." if @scan.reading?
          @scan.items.map { |i| { "name" => i.name, "amount" => Money.to_input(i.amount_cents), "envelope_id" => i.envelope_id } }
        end
        paid_with = envelope_id_param(:paid_from_envelope_id)
        entries = Receipts::Confirm.call(scan: @scan, user: Current.user, lines: lines, paid_with: paid_with)
        Receipts::Notifier.new(@scan.reload).confirmed
        s = fresh_serializer
        full = entry_scope.where(id: entries.map(&:id)).order(:id)
        render_data({ receipt_scan: s.receipt_scan(@scan), entries: full.map { |e| s.entry(e) } }, status: :created)
      end

      def destroy
        @scan.update!(status: "discarded") if @scan.open?
        Receipts::Notifier.new(@scan).inbox
        render_data(serializer.receipt_scan(@scan))
      end

      private
        def set_scan
          @scan = household.receipt_scans.includes(:items, :spends).find(params[:id])
        end
    end
  end
end
