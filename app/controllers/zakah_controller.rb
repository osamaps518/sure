class ZakahController < ApplicationController
  include ZakahFeatureGuardable

  def show
    @statement = Zakah::Statement.new(Current.user, import_prices: true)
  end
end
