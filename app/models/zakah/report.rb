# The Zakah page and assistant use the same valuation from the hawl walk.
class Zakah::Report
  # Years saved in one page load; more stay for the next load.
  MAX_ROLL_OVERS = 10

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

  def unpaid_year = years.find { |year| year.due_amount && !year.paid? }

  def projected_due
    Zakah::Calculator.projected_due(net: net.net, comparison: comparison, rules: rules) if valued_on == today
  end

  def calendar = @calendar ||= Zakah::Calendar.for(rules.hawl.value.fetch(:calendar))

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
