# The Zakah page and assistant use the same valuation from the hawl walk.
class Zakah::Report
  # Years saved in one page load; more stay for the next load.
  MAX_ROLL_OVERS = 10

  # The latest saved year, valued again on its anniversary.
  LastYear = Data.define(:year, :hawl, :breakdown, :nisab, :net, :result)

  attr_reader :user, :today, :setting, :rules, :prices, :hawl, :net, :comparison, :result

  # roll_over: save each completed hawl year and value the next one. Only the
  # Zakah page asks for it; the assistant only reads.
  def initialize(user, today: Date.current, import_prices: false, roll_over: false)
    @user = user
    @today = today
    @setting = user.zakah_setting_or_default
    @rules = setting.rules
    @net_wealth = Zakah::NetWealth.new(user, rules: rules)
    @import_prices = import_prices
    evaluate
    MAX_ROLL_OVERS.times do
      break unless roll_over && save_completed_year

      evaluate
    end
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

  # The user's own completed years, newest first.
  def years = @years ||= user.zakah_years.order(anniversary_on: :desc).to_a

  def calendar = @calendar ||= Zakah::Calendar.for(rules.hawl.value.fetch(:calendar))

  # While the hawl that started at the latest saved year's anniversary is
  # pending, that year's due result, so the page can keep showing it. Nil
  # otherwise, or when the year can't be valued as due again.
  def last_year
    return @last_year if defined?(@last_year)

    @last_year = (value_last_year if result.status == :hawl_pending)
  end

  private
    def evaluate
      walk = Zakah::Hawl.new(user, net_wealth: @net_wealth)
      if @import_prices
        @prices = Zakah::PriceHistory.new(@net_wealth, today: today,
                                          valued_on: [ walk.saved_anniversary_on || today, today ].min,
                                          hawl_start_on: walk.saved_start_on || Zakah::PriceHistory.recent_start(today))
                                     .import_if_missing
      end
      @hawl = walk.status(today)
      @net = Zakah::Calculator.net(breakdown, rules: rules)
      @comparison = Zakah::Calculator.compare(net: net.net, nisab: nisab)
      @result = Zakah::Calculator.result(hawl: hawl, comparison: comparison, net: net.net, rules: rules)
      @hawl_history = nil
    end

    def value_last_year
      year = years.first
      return unless year && year.anniversary_on == hawl.confirmed_start_on

      last_hawl = Zakah::Hawl.new(user, net_wealth: @net_wealth, saved_before: year.anniversary_on).status(today)
      return unless last_hawl.complete && last_hawl.anniversary_on == year.anniversary_on

      last_net = Zakah::Calculator.net(last_hawl.valuation_breakdown, rules: rules)
      last_comparison = Zakah::Calculator.compare(net: last_net.net, nisab: last_hawl.valuation_nisab)
      last_result = Zakah::Calculator.result(hawl: last_hawl, comparison: last_comparison, net: last_net.net, rules: rules)
      return unless last_result.status == :due

      LastYear.new(year: year, hawl: last_hawl, breakdown: last_hawl.valuation_breakdown, nisab: last_hawl.valuation_nisab,
                   net: last_net, result: last_result)
    end

    # Saves the year a confirmed hawl just completed, so the next walk starts
    # at its anniversary. Waits while prices are importing, so a year isn't
    # saved as incomplete only because quotes are still on their way.
    def save_completed_year
      return false unless hawl.complete && hawl.confirmed_start_on
      return false if prices&.importing
      return false unless result.status.in?(%i[due incomplete])

      user.zakah_years.record!(anniversary_on: hawl.anniversary_on, due: result.due)
      @years = nil
      true
    end
end
