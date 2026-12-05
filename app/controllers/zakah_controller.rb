class ZakahController < ApplicationController
  include ZakahFeatureGuardable

  def show
    @report = Zakah::Report.new(Current.user, import_prices: true, roll_over: true)
  end
end
