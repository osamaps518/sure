# The lunar year the wealth has to stay above nisab for.
class Zakah::Hawl
  # *_on are Dates and *_hijri their Zakah::HijriDate, nil when unknown.
  Status = Data.define(:found_start_on, :confirmed_start_on, :anniversary_on, :complete, :gaps,
                       :confirmed_start_hijri, :anniversary_hijri, :since_at_least_on, :below_nisab_today,
                       :reset, :start_breakdown, :valuation_breakdown, :valuation_nisab) do
    def initialize(confirmed_start_hijri: nil, anniversary_hijri: nil, since_at_least_on: nil, below_nisab_today: false,
                   reset: nil, start_breakdown: nil, valuation_breakdown: nil, valuation_nisab: nil, **)
      super
    end
  end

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

  def initialize(user, net_wealth: nil)
    @user = user
    @net_wealth = net_wealth
  end

  def saved_start_on
    setting.hawl_start_on if setting.hawl_confirmed_at.present?
  end

  def saved_anniversary_on
    start_on = saved_start_on
    calendar.anniversary(start_on, missing_day: rules.fetch(:missing_day)) if start_on
  end

  # today is a Date in the family's time zone (Date.current in a request).
  def status(today)
    first = Zakah::PriceHistory.recent_start(today)
    start_on = saved_start_on
    anniversary_on = saved_anniversary_on
    if start_on && start_on < first
      last_needed = anniversary_on ? [ anniversary_on, today ].min : start_on
      earlier = start_on..[ last_needed, first - 1 ].min
    end
    breakdowns = net_wealth.between(first, today, earlier: earlier)
    thresholds = Zakah::Nisab.new(user).between(first, today, earlier: earlier)

    if start_on.nil?
      return unknown_status(breakdowns.fetch(today), thresholds.fetch(today))
    end

    gaps = []
    start_hijri = calendar.from_date(start_on)
    anniversary_hijri = anniversary_on && calendar.from_date(anniversary_on)
    gaps << outside_calendar_gap(start_on, start_hijri) if anniversary_hijri.nil?
    complete = complete?(today, anniversary_on)
    valued_on = complete ? anniversary_on : today

    Status.new(found_start_on: nil, confirmed_start_on: start_on, anniversary_on: anniversary_on,
               complete: complete, gaps: gaps, confirmed_start_hijri: start_hijri, anniversary_hijri: anniversary_hijri,
               start_breakdown: breakdowns.fetch(start_on),
               valuation_breakdown: breakdowns.fetch(valued_on), valuation_nisab: thresholds.fetch(valued_on))
  end

  private
    def setting = @setting ||= user.zakah_setting_or_default

    def net_wealth = @net_wealth ||= Zakah::NetWealth.new(user)

    def rules = net_wealth.rules.hawl.value

    def calendar = @calendar ||= Zakah::Calendar.for(rules.fetch(:calendar))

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

    def unknown_status(breakdown, threshold)
      Status.new(found_start_on: nil, confirmed_start_on: nil, anniversary_on: nil, complete: false,
                 gaps: [ Zakah::Gap::NOT_BUILT ], valuation_breakdown: breakdown, valuation_nisab: threshold)
    end
end
