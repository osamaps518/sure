# Everything the zakah figures read for one user over a window of dates,
# loaded in a handful of queries and then looked up in memory: the ticked
# accounts, their balances, holdings (for long-term shares) and stored FX
# rates. A walk over many days then runs no query per day.
#
# Read only: it never calls a rate provider (the page must not wait on one)
# and never writes. A date outside the window raises rather than reading a
# value the window didn't load.
class Zakah::Ledger
  # A rate may be at most this many days older than the date it values, and
  # never newer. Same window ExchangeRate uses for its nearest-rate lookups.
  MAX_RATE_AGE_DAYS = ExchangeRate::NEAREST_RATE_LOOKBACK_DAYS
  # Holdings are looked up on or before a date; a month covers gaps in
  # materialized holdings without loading an account's whole history.
  HOLDINGS_LOOKBACK_DAYS = 31

  # One account on one day, in the report currency. nil amounts come with gaps.
  Values = Data.define(:total, :cash, :interest, :gaps)

  attr_reader :user, :window

  def initialize(user, today: Date.current, window_days: 0)
    @user = user
    @window = (today - window_days)..today
  end

  def currency = user.family.currency
  def zakah_setting = @zakah_setting ||= user.zakah_setting
  def rules = @rules ||= Zakah::Madhab.for(zakah_setting&.madhab || "islamweb")

  # Ticked accounts the user can still open (ZakahAccountSetting.accessible_for
  # rechecks access on every read). Closed accounts stay: their history counts.
  def included_accounts
    @included_accounts ||= settings_by_account_id.values.map(&:account)
  end

  def setting_for(account) = settings_by_account_id.fetch(account.id)

  def account_values(account, date)
    ensure_in_window!(date)
    row = balance_row(account, date)
    # Before an account's first balance row it held nothing (it didn't exist
    # in Sure yet). history_starts lists accounts where that matters.
    return Values.new(total: zero, cash: zero, interest: zero, gaps: []) if row.nil?

    rate, gap = rate_for(account.currency, date)
    return Values.new(total: nil, cash: nil, interest: nil, gaps: [ gap ]) if rate.nil?

    cash_native, cash_gaps = cash_portion(account, row, date)
    Values.new(
      total: money(row.end_balance * rate),
      cash: cash_native && money(cash_native * rate),
      interest: money((setting_for(account).interest_amount || 0) * rate),
      gaps: cash_gaps
    )
  end

  # Accounts whose history starts inside the window, with that first date:
  # they counted as 0 on the days before it.
  def history_starts
    first_rows.filter_map do |account_id, first_date|
      [ settings_by_account_id[account_id].account, first_date ] if first_date > window.first
    end
  end

  private
    def zero = Money.new(0, currency)
    def money(amount) = Money.new(amount, currency)

    def ensure_in_window!(date)
      raise ArgumentError, "#{date} is outside the ledger window #{window}" unless window.cover?(date)
    end

    def settings_by_account_id
      @settings_by_account_id ||= ZakahAccountSetting.accessible_for(user).counted
        .joins(:account).merge(Account.historical)
        .includes(account: :accountable)
        .index_by(&:account_id)
    end

    def account_ids = settings_by_account_id.keys

    # Rows in each account's own currency, oldest first, plus the last row
    # before the window so its first day has a value.
    def balances_by_account
      @balances_by_account ||= begin
        own_currency = Balance.joins(:account).where(account_id: account_ids)
                              .where("balances.currency = accounts.currency")
        in_window = own_currency.where(date: window)
        before = own_currency.where(date: ...window.first)
                             .select("DISTINCT ON (balances.account_id) balances.*")
                             .order("balances.account_id, balances.date DESC")
        (before.to_a + in_window.to_a).group_by(&:account_id).transform_values { |rows| rows.sort_by(&:date) }
      end
    end

    def first_rows
      @first_rows ||= Balance.where(account_id: account_ids).group(:account_id).minimum(:date)
    end

    def balance_row(account, date) = latest_in(balances_by_account.fetch(account.id, []), date)

    # The cash part of a long-term investment account, for :cash_only: the
    # balance less the holdings, each converted on its own, as
    # InvestmentStatement does. end_cash_balance can be absent, or the whole
    # balance when a provider sends no cash figure, which would count the
    # holdings as cash. A holding in a currency with no rate is a gap, never
    # converted 1:1.
    def cash_portion(account, row, date)
      return [ nil, [] ] unless setting_for(account).asset_kind == "long_term_fixed"

      holdings = holdings_on(account, date)
      return [ [ row.end_cash_balance, 0 ].max, [] ] if holdings.nil?

      from_account, account_gap = rate_for(account.currency, date)
      total = 0
      holdings.each do |holding|
        if holding.currency == account.currency
          total += holding.amount
        else
          to_report, gap = rate_for(holding.currency, date)
          return [ nil, [ gap || account_gap ] ] if to_report.nil? || from_account.nil?

          total += holding.amount * to_report / from_account
        end
      end
      [ [ row.end_balance - total, 0 ].max, [] ]
    end

    # The holdings of the latest holdings date on or before `date`, or nil.
    def holdings_on(account, date)
      by_date = holdings_by_account.fetch(account.id, {})
      day = by_date.keys.select { |d| d <= date }.max
      day && by_date[day]
    end

    def holdings_by_account
      @holdings_by_account ||= begin
        ids = settings_by_account_id.values.select { |s| s.asset_kind == "long_term_fixed" }.map(&:account_id)
        Holding.where(account_id: ids, date: (window.first - HOLDINGS_LOOKBACK_DAYS)..window.last)
               .group_by(&:account_id).transform_values { |rows| rows.group_by(&:date) }
      end
    end

    # [rate, nil] or [nil, Zakah::Gap]. The report currency converts at 1.
    def rate_for(from, date)
      return [ 1, nil ] if from == currency

      rate = latest_rate(from, date)
      rate ? [ rate.rate, nil ] : [ nil, Zakah::Gap.new(reason: :missing_fx_rate, subject: from, on: date) ]
    end

    # The newest stored rate from `code` into the report currency on or before
    # `date` and at most MAX_RATE_AGE_DAYS old; else the same through USD.
    def latest_rate(code, date)
      direct = latest_in(rates.fetch([ code, currency ], []), date, max_age: MAX_RATE_AGE_DAYS)
      return direct if direct || currency == "USD" || code == "USD"

      via = latest_in(rates.fetch([ code, "USD" ], []), date, max_age: MAX_RATE_AGE_DAYS)
      usd = latest_in(rates.fetch([ "USD", currency ], []), date, max_age: MAX_RATE_AGE_DAYS)
      return nil unless via && usd

      ExchangeRate.new(from_currency: code, to_currency: currency, rate: via.rate * usd.rate, date: [ via.date, usd.date ].min)
    end

    # Every currency a value may need converting from.
    def rate_codes
      account_codes = settings_by_account_id.values.map { |setting| setting.account.currency }
      holding_codes = holdings_by_account.values.flat_map { |by_date| by_date.values.flatten.map(&:currency) }
      (account_codes + holding_codes).uniq - [ currency ]
    end

    def rates
      @rates ||= begin
        codes = rate_codes
        if codes.empty?
          {}
        else
          ExchangeRate.where("rate > 0")
                      .where(from_currency: codes + [ "USD" ], to_currency: [ currency, "USD" ])
                      .where(date: (window.first - MAX_RATE_AGE_DAYS)..window.last)
                      .order(:date)
                      .group_by { |rate| [ rate.from_currency, rate.to_currency ] }
        end
      end
    end

    # The last row dated on or before `date` (rows sorted by date), optionally
    # no older than max_age days. Binary search: rows can be dense over years.
    def latest_in(rows, date, max_age: nil)
      index = rows.bsearch_index { |row| row.date > date }
      candidate = index.nil? ? rows.last : (index.zero? ? nil : rows[index - 1])
      return nil if candidate.nil?
      return nil if max_age && candidate.date < date - max_age

      candidate
    end
end
