# The lunar year the wealth has to stay above nisab for.
class Zakah::Hawl
  # *_on are Dates and *_hijri their Zakah::HijriDate, nil when unknown.
  # next_anniversary_reached: a later hawl year has also completed, which the
  # valuation on anniversary_on doesn't cover.
  Status = Data.define(:found_start_on, :confirmed_start_on, :anniversary_on, :complete, :gaps,
                       :confirmed_start_hijri, :anniversary_hijri, :since_at_least_on, :below_nisab_today,
                       :next_anniversary_reached, :reset, :start_breakdown, :valuation_breakdown, :valuation_nisab) do
    def initialize(confirmed_start_hijri: nil, anniversary_hijri: nil, since_at_least_on: nil, below_nisab_today: false,
                   next_anniversary_reached: false, reset: nil, start_breakdown: nil, valuation_breakdown: nil,
                   valuation_nisab: nil, **)
      super
    end
  end

  Drop = Data.define(:start_on, :on, :net, :nisab)

  # :any_day: any valued day below nisab breaks the hawl. :at_ends: nisab is
  # needed only at the start and on the anniversary, so only a valued day with
  # nothing left (net 0) breaks it.
  BREAK_RULES = %i[any_day at_ends].freeze

  # These gaps mean account history can't verify the hawl start date.
  HISTORY_GAP_REASONS = %i[before_history no_balance_history missing_fx_rate missing_asset_kind unclassified_asset].freeze

  # gaps holds those Zakah::Gaps; accounts lists [account, history_starts_on]
  # for each account whose history starts after the date.
  HistoryCheck = Data.define(:gaps, :accounts)

  # What the net wealth on the hawl start date (a Zakah::NetWealth::Breakdown)
  # can't show.
  def self.history_check(breakdown, on:)
    gaps = breakdown.lines.flat_map(&:gaps).select { |gap| HISTORY_GAP_REASONS.include?(gap.reason) }.uniq
    accounts = breakdown.lines
      .select { |line| line.history_starts_on && line.history_starts_on > on }
      .map { |line| [ line.account, line.history_starts_on ] }

    HistoryCheck.new(gaps: gaps, accounts: accounts)
  end

  attr_reader :user

  # saved_before: walk as if only the years saved before this date existed,
  # so the latest saved year can be valued again on its anniversary.
  def initialize(user, net_wealth: nil, saved_before: nil)
    @user = user
    @net_wealth = net_wealth
    @saved_before = saved_before
  end

  # The confirmed start, or the anniversary of the last saved year once a hawl
  # has rolled over. Saved years anchor the next cycle without changing the
  # user's own date, so payments never move it.
  def saved_start_on
    return if setting.hawl_confirmed_at.blank?

    [ setting.hawl_start_on, last_year_on ].compact.max
  end

  def saved_anniversary_on
    start_on = saved_start_on
    calendar.anniversary(start_on, missing_day: rules.fetch(:missing_day)) if start_on
  end

  # today is a Date in the family's time zone (Date.current in a request).
  def status(today)
    break_rule = rules.fetch(:break_below_nisab)
    raise ArgumentError, "unknown break_below_nisab: #{break_rule.inspect}" unless BREAK_RULES.include?(break_rule)

    first = Zakah::PriceHistory.recent_start(today)
    start_on = saved_start_on
    anniversary_on = saved_anniversary_on
    if start_on && start_on < first
      last_needed = anniversary_on ? [ anniversary_on, today ].min : start_on
      earlier = start_on..[ last_needed, first - 1 ].min
    end
    breakdowns = net_wealth.between(first, today, earlier: earlier)
    thresholds = Zakah::Nisab.new(user).between(first, today, earlier: earlier)

    if start_on && anniversary_on
      reset = first_drop(start_on, [ today, anniversary_on ].min, breakdowns, thresholds)
    end
    discovery = discover_start(first, today, breakdowns, thresholds)
    if start_on.nil? || reset
      return unconfirmed_status(discovery, today, breakdowns, thresholds, reset: reset)
    end

    confirmed_status(start_on, anniversary_on, discovery[:found_start_on], today, breakdowns, thresholds)
  end

  private
    def setting = @setting ||= user.zakah_setting_or_default

    def last_year_on
      return @last_year_on if defined?(@last_year_on)

      years = user.zakah_years
      years = years.where(anniversary_on: ...@saved_before) if @saved_before
      @last_year_on = years.maximum(:anniversary_on)
    end

    def net_wealth = @net_wealth ||= Zakah::NetWealth.new(user)

    def rules = net_wealth.rules.hawl.value

    def calendar = @calendar ||= Zakah::Calendar.for(rules.fetch(:calendar))

    def comparison_on(day, breakdowns, thresholds)
      net = Zakah::Calculator.net(breakdowns.fetch(day), rules: net_wealth.rules).net
      [ net, Zakah::Calculator.compare(net: net, nisab: thresholds.fetch(day)) ]
    end

    def first_drop(start_on, through, breakdowns, thresholds)
      ((start_on + 1)..through).each do |day|
        net, comparison = comparison_on(day, breakdowns, thresholds)
        next unless breaks_hawl?(net, comparison)

        return Drop.new(start_on: start_on, on: day, net: net.amount, nisab: thresholds.fetch(day).threshold)
      end
      nil
    end

    def breaks_hawl?(net, comparison)
      return false unless comparison.status == :below_nisab

      rules.fetch(:break_below_nisab) == :any_day || net.amount.zero?
    end

    # Walks back from today to the last valued day that breaks the hawl. A low
    # that doesn't break it (:at_ends) is passed over, so the start is the
    # earliest day at or above nisab since that break. A walk that passes over
    # only lows to an unknown day or the history limit found no start and
    # today is below nisab, as a low today shows under :any_day.
    def discover_start(first, today, breakdowns, thresholds)
      below_today = { found_start_on: nil, below_nisab_today: true, gaps: [] }
      first_above = nil
      today.downto(first) do |day|
        net, comparison = comparison_on(day, breakdowns, thresholds)
        case comparison.status
        when :at_or_above_nisab
          first_above = day
        when :below_nisab
          next unless breaks_hawl?(net, comparison)

          return { found_start_on: first_above, below_nisab_today: first_above.nil?, gaps: [] }
        when :incomplete
          return below_today if first_above.nil? && day < today

          gaps = [ Zakah::Gap.new(reason: :hawl_day_unknown, on: day), *comparison.gaps ].uniq
          return { since_at_least_on: first_above, gaps: gaps }
        end
      end
      return below_today if first_above.nil?

      { since_at_least_on: first_above, gaps: [ Zakah::Gap.new(reason: :hawl_history_limit, on: first) ] }
    end

    def unconfirmed_status(discovery, today, breakdowns, thresholds, reset:)
      found = discovery[:found_start_on]
      gaps = discovery.fetch(:gaps)
      if found
        start_breakdown = breakdowns.fetch(found)
        anniversary = calendar.anniversary(found, missing_day: rules.fetch(:missing_day))
        anniversary_hijri = calendar.from_date(anniversary) if anniversary
        gaps << Zakah::Gap.new(reason: :hawl_start_unconfirmed, on: found)
        gaps << outside_calendar_gap(found, calendar.from_date(found)) unless anniversary_hijri
      end

      Status.new(found_start_on: found, confirmed_start_on: nil, anniversary_on: anniversary, complete: false,
                 anniversary_hijri: anniversary_hijri, since_at_least_on: discovery[:since_at_least_on],
                 below_nisab_today: discovery.fetch(:below_nisab_today, false), gaps: gaps,
                 reset: reset, start_breakdown: start_breakdown,
                 valuation_breakdown: breakdowns.fetch(today), valuation_nisab: thresholds.fetch(today))
    end

    def confirmed_status(start_on, anniversary_on, found, today, breakdowns, thresholds)
      start_hijri = calendar.from_date(start_on)
      anniversary_hijri = calendar.from_date(anniversary_on) if anniversary_on
      gaps = anniversary_hijri ? [] : [ outside_calendar_gap(start_on, start_hijri) ]
      complete = complete?(today, anniversary_on)
      valued_on = complete ? anniversary_on : today
      next_anniversary = calendar.anniversary(anniversary_on, missing_day: rules.fetch(:missing_day)) if complete
      found = nil if found && found > start_on

      Status.new(found_start_on: found, confirmed_start_on: start_on, anniversary_on: anniversary_on,
                 complete: complete, gaps: gaps, confirmed_start_hijri: start_hijri, anniversary_hijri: anniversary_hijri,
                 next_anniversary_reached: next_anniversary.present? && today >= next_anniversary,
                 start_breakdown: breakdowns.fetch(start_on),
                 valuation_breakdown: breakdowns.fetch(valued_on), valuation_nisab: thresholds.fetch(valued_on))
    end

    def complete?(today, anniversary_on)
      return false if anniversary_on.nil?

      case rules.fetch(:anniversary_check)
      when :on_anniversary then today >= anniversary_on
      else raise ArgumentError, "unknown anniversary_check: #{rules.fetch(:anniversary_check).inspect}"
      end
    end

    # Names the date the calendar can't place: the start itself, or only the
    # anniversary a year later.
    def outside_calendar_gap(start_on, start_hijri)
      if start_hijri.nil?
        Zakah::Gap.new(reason: :outside_calendar_range, subject: :hawl_start_on, on: start_on)
      else
        Zakah::Gap.new(reason: :outside_calendar_range, subject: :anniversary_on)
      end
    end
end
