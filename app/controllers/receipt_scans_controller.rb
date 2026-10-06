# Receipt scans: photograph (or pick) a receipt, let the vision model suggest
# an envelope per line, then a person checks and confirms. Nothing touches the
# ledger until #update (Receipts::Confirm).
class ReceiptScansController < ApplicationController
  include ActiveStorage::SetCurrent

  ACCEPTED = %r{\A(image/[a-z0-9.+-]+|application/pdf)\z}

  before_action :set_scan, only: %i[show update destroy image retry]

  def new
  end

  def create
    file = params[:image]
    return refuse("Pick a photo or a PDF of the receipt.") unless file.respond_to?(:content_type)
    return refuse("Receipts must be a photo or a PDF.") unless file.content_type.to_s.match?(ACCEPTED)
    return refuse("That's #{ReceiptScan::DAILY_LIMIT} receipts today. Try again tomorrow.") if ReceiptScan.limit_reached?(Current.household)

    @scan = Current.household.receipt_scans.new(user: Current.user, source: coach? ? "coach" : "camera")
    @scan.image.attach(file)
    return refuse(@scan.errors.full_messages.to_sentence) unless @scan.save

    Receipts::ReadJob.perform_later(@scan.id)
    Receipts::Notifier.new(@scan).inbox
    if coach?
      coach_reply
    elsif request.format.json?
      render json: { url: receipt_scan_path(@scan) }, status: :created
    else
      redirect_to receipt_scan_path(@scan), status: :see_other
    end
  end

  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
    @envelopes = @snapshot.spendable
  end

  def update
    entries = Receipts::Confirm.call(scan: @scan, user: Current.user,
      lines: lines_param, paid_with: params.dig(:receipt, :paid_with))
    Receipts::Notifier.new(@scan.reload).confirmed
    flash[:effects] = effects_for(entries).to_json
    redirect_to root_path, status: :see_other
  rescue Ledger::Error => e
    @error = e.message
    @snapshot = Ledger::Snapshot.new(Current.household)
    @envelopes = @snapshot.spendable
    @lines = lines_param
    render :show, status: :unprocessable_entity
  end

  def destroy
    @scan.update!(status: "discarded") if @scan.open?
    Receipts::Notifier.new(@scan).inbox
    redirect_to root_path, notice: "Receipt discarded. Nothing was deducted.", status: :see_other
  end

  def retry
    if @scan.failed? && (@scan.image.attached? || @scan.email_text.present?)
      @scan.update!(status: "reading", error: nil)
      Receipts::ReadJob.perform_later(@scan.id)
    end
    redirect_to receipt_scan_path(@scan), status: :see_other
  end

  # Tenancy-checked, then a 5-minute signed URL (same rule as entry receipts).
  def image
    raise ActiveRecord::RecordNotFound unless @scan.image.attached?
    file = @scan.photo? && @scan.image.variable? ? @scan.image.variant(:full).processed : @scan.image
    response.headers["Cache-Control"] = "private, no-store"
    redirect_to file.url(expires_in: 5.minutes, disposition: :inline), allow_other_host: true
  end

  private
    def set_scan
      @scan = Current.household.receipt_scans.find(params[:id])
    end

    def coach? = params[:source] == "coach"

    def lines_param
      raw = params.dig(:receipt, :lines)
      raw = raw.to_unsafe_h.values if raw.respond_to?(:to_unsafe_h)
      Array(raw).map { |l| l.to_h.slice("name", "amount", "envelope_id") }
    end

    def refuse(message)
      if coach?
        @limited = CoachMessage.new(role: "assistant", status: "error", content: message)
        render "coaches/messages/limited", formats: :turbo_stream, status: :unprocessable_entity
      elsif request.format.json?
        render json: { error: message }, status: :unprocessable_entity
      else
        redirect_to root_path, alert: message, status: :see_other
      end
    end

    def coach_reply
      @question = CoachMessage.create!(household: Current.household, user: Current.user, role: "user",
        status: "done", content: "Here's a receipt.", receipt_scan: @scan)
      @reply = CoachMessage.create!(household: Current.household, user: Current.user, role: "assistant",
        status: "pending", receipt_scan: @scan)
      render "coaches/messages/create", formats: :turbo_stream
    end

    def effects_for(entries)
      fmt = ->(c) { Current.household.format_money(c) }
      parts = entries.map { |e| "#{e.spend.budget_envelope.name} #{fmt.(e.spend.amount_cents)}" }
      [ [ "sfx", 0, "chaching" ], [ "toast", 300, "Receipt recorded: #{parts.to_sentence}" ] ]
    end
end
