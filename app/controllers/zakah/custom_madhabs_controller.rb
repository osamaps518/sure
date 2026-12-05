class Zakah::CustomMadhabsController < ApplicationController
  include ZakahFeatureGuardable

  def edit
    @setting = zakah_setting
  end

  # Saves the user's own rules and switches them to follow those rules.
  def update
    @setting = zakah_setting!

    if @setting.update(custom_madhab_params.merge(madhab: Zakah::Madhab::CUSTOM))
      redirect_to zakah_path, notice: t(".saved")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def custom_madhab_params
      permitted = params.require(:zakah_setting).permit(:custom_madhab_name, custom_rules: Zakah::Madhabs::Custom::OPTIONS.keys)
      { custom_madhab_name: permitted[:custom_madhab_name], custom_rules: permitted.fetch(:custom_rules, {}).to_h }
    end
end
