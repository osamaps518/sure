# What the Zakah page works out for one user on one day: the hawl, the net
# wealth and nisab it is valued against, and the zakah due. The page and its
# "How was this calculated?" dialog read the same figures from here.
class Zakah::Statement
  attr_reader :user, :today, :rules, :hawl, :breakdown, :nisab, :hawl_history, :net, :comparison, :result

  # import_prices queues the price history the hawl needs and isn't stored
  # yet, without waiting for it. Only the page asks for that: the dialog reads
  # the figures the page has already shown.
  def initialize(user, today: Date.current, import_prices: false)
    @user = user
    @today = today
    @rules = user.zakah_setting_or_default.rules
    net_wealth = Zakah::NetWealth.new(user, rules: @rules)
    walk = Zakah::Hawl.new(user, net_wealth: net_wealth)
    @preparing_prices = import_prices && price_history(net_wealth, walk).import_if_missing
    @hawl = walk.status(today)
    @breakdown = @hawl.valuation_breakdown
    @nisab = @hawl.valuation_nisab
    @hawl_history = history_check
    @net = Zakah::Calculator.net(@breakdown, rules: @rules)
    @comparison = Zakah::Calculator.compare(net: @net.net, nisab: @nisab)
    @result = Zakah::Calculator.result(hawl: @hawl, comparison: @comparison, net: @net.net, rules: @rules)
  end

  # Whether missing price history is downloading.
  def preparing_prices? = @preparing_prices

  # The ticked assets that add to the zakatable total. An overdrawn one adds
  # nothing: the debts count what it owes.
  def counted_lines = breakdown.asset_lines.select { |line| line.counted? && !line.overdrawn? }

  # The ticked assets left out of the total: not zakatable, or waiting for review.
  def uncounted_lines = breakdown.asset_lines.select { |line| line.treatment.in?(%i[exempt review]) }

  private
    def price_history(net_wealth, walk)
      Zakah::PriceHistory.new(net_wealth, today: today,
                                          valued_on: [ walk.saved_anniversary_on || today, today ].min,
                                          hawl_start_on: walk.saved_start_on || Zakah::PriceHistory.recent_start(today))
    end

    def history_check
      return unless hawl.start_breakdown

      Zakah::Hawl.history_check(hawl.start_breakdown, on: hawl.confirmed_start_on || hawl.found_start_on)
    end
end
