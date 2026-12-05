class Zakah::MadhabsController < ApplicationController
  include ZakahFeatureGuardable

  def edit
    @setting = zakah_setting
  end

  # Saves only which madhab the user follows.
  def update
    setting = zakah_setting!

    if setting.update(madhab: params.require(:zakah_setting).fetch(:madhab))
      redirect_to zakah_path, notice: t(".saved")
    else
      redirect_to zakah_path, alert: t(".invalid")
    end
  end
end
