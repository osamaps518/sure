class ZakahController < ApplicationController
  include ZakahFeatureGuardable

  def show
    @today = Date.current
    @setting = zakah_setting
    @rules = @setting.rules
    net_wealth = Zakah::NetWealth.new(Current.user, rules: @rules)
    hawl = Zakah::Hawl.new(Current.user, net_wealth: net_wealth)
    @prices = Zakah::PriceHistory.new(net_wealth, today: @today,
                                      valued_on: [ hawl.saved_anniversary_on || @today, @today ].min,
                                      hawl_start_on: hawl.saved_start_on || Zakah::PriceHistory.recent_start(@today))
                                 .import_if_missing
    @hawl = hawl.status(@today)
    @breakdown = @hawl.valuation_breakdown
    @nisab = @hawl.valuation_nisab
    @hawl_history = hawl_history(@hawl)
    @net = Zakah::Calculator.net(@breakdown, rules: @rules)
    @comparison = Zakah::Calculator.compare(net: @net.net, nisab: @nisab)
    @result = Zakah::Calculator.result(hawl: @hawl, comparison: @comparison, net: @net.net, rules: @rules)
    @fitr = Zakah::Fitr.for(people: params[:fitr_people], price_per_kg: params[:fitr_price_per_kg],
                            currency: Current.family.primary_currency_code, rules: @rules, today: @today)
  end

  private
    def hawl_history(hawl)
      return unless hawl.start_breakdown

      Zakah::Hawl.history_check(hawl.start_breakdown, on: hawl.confirmed_start_on || hawl.found_start_on)
    end
end
