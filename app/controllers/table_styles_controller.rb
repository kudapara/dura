# Settings: how the table looks to the signed-in user (User#table_style). A
# user setting, not a household one: it follows them into every household and
# their pocket, and never changes what other members see. Web only; the API
# has no table, so it has no table style.
class TableStylesController < ApplicationController
  def update
    style = params[:table_style].to_s
    saved = User::PICKABLE_TABLE_STYLES.include?(style) && Current.user.update(table_style: style)

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace("table-style", partial: "settings/table_style",
          locals: { user: Current.user.reload, status: saved ? :saved : :invalid, heading: params[:heading] == "h2" ? :h2 : nil }),
          status: saved ? :ok : :unprocessable_entity
      end
      format.html do
        if saved
          redirect_to settings_section_path("appearance", anchor: "table-style"), notice: "Table style saved.", status: :see_other
        else
          redirect_to settings_section_path("appearance", anchor: "table-style"), alert: "Pick one of the table styles.", status: :see_other
        end
      end
    end
  end
end
