class ZakahController < ApplicationController
  include ZakahFeatureGuardable

  def show
    @report = Zakah::Report.new(Current.user, import_prices: true)
    @fitr = Zakah::Fitr.for(people: params[:fitr_people], price_per_kg: params[:fitr_price_per_kg],
                           currency: Current.family.primary_currency_code, rules: @report.rules, today: @report.today)
  end
end
