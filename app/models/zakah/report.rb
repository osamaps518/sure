# The Zakah page and assistant use the same valuation from the hawl walk.
class Zakah::Report
  attr_reader :today, :setting, :rules, :prices, :hawl, :net, :comparison, :result

  def initialize(user, today: Date.current, import_prices: false)
    @today = today
    @setting = user.zakah_setting_or_default
    @rules = setting.rules
    net_wealth = Zakah::NetWealth.new(user, rules: rules)
    walk = Zakah::Hawl.new(user, net_wealth: net_wealth)
    if import_prices
      @prices = Zakah::PriceHistory.new(net_wealth, today: today,
                                        valued_on: [ walk.saved_anniversary_on || today, today ].min,
                                        hawl_start_on: walk.saved_start_on || Zakah::PriceHistory.recent_start(today))
                                   .import_if_missing
    end
    @hawl = walk.status(today)
    @net = Zakah::Calculator.net(breakdown, rules: rules)
    @comparison = Zakah::Calculator.compare(net: net.net, nisab: nisab)
    @result = Zakah::Calculator.result(hawl: hawl, comparison: comparison, net: net.net, rules: rules)
  end

  def breakdown = hawl.valuation_breakdown
  def nisab = hawl.valuation_nisab
  def valued_on = hawl.complete ? hawl.anniversary_on : today

  def difference_from_nisab
    net.net.amount - nisab.threshold if comparison.status != :incomplete
  end

  def hawl_history
    return unless hawl.start_breakdown

    @hawl_history ||= Zakah::Hawl.history_check(hawl.start_breakdown, on: hawl.confirmed_start_on || hawl.found_start_on)
  end
end
