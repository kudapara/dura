# The household's list of extra costs (bank charge, platform fee, VAT): add
# one, rename it or change its kind, archive it and bring it back. An archived
# type is no longer offered but stays on the payments that used it.
class ChargeTypesController < ApplicationController
  before_action :set_charge_type, only: %i[update destroy]

  def index
    @charge_types = ChargeType.for(Current.household).to_a
    @charge_type = Current.household.charge_types.new(category: "fee")
  end

  def create
    @charge_type = Current.household.charge_types.new(charge_type_params)
    if @charge_type.save
      redirect_to charge_types_path, notice: "Added #{@charge_type.name}.", status: :see_other
    else
      @charge_types = ChargeType.for(Current.household).to_a
      render :index, status: :unprocessable_entity
    end
  end

  def update
    attributes = charge_type_params
    attributes = attributes.merge(archived_at: nil) if params[:restore].present?
    if @charge_type.update(attributes)
      redirect_to charge_types_path, notice: "Saved.", status: :see_other
    else
      redirect_to charge_types_path, alert: @charge_type.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def destroy
    @charge_type.update!(archived_at: Time.current)
    redirect_to charge_types_path, notice: "#{@charge_type.name} archived. Payments that used it keep it.", status: :see_other
  end

  private
    def set_charge_type
      @charge_type = Current.household.charge_types.find(params[:id])
    end

    def charge_type_params
      params.fetch(:charge_type, {}).permit(:name, :category)
    end
end
