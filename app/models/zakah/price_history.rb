# The hawl can need quotes outside normal account sync windows. Queue those
# imports without calling the provider from the page.
class Zakah::PriceHistory
  # Cap how long the page shows "preparing" if the job stalls.
  PENDING_TTL = 15.minutes
  # Back off between page loads when the provider couldn't fill a range.
  RETRY_AFTER = 6.hours

  attr_reader :user, :today, :retry_at

  def self.recent_start(today) = today - 1.year

  def initialize(net_wealth, today:, valued_on: today, hawl_start_on: nil)
    @net_wealth = net_wealth
    @user = net_wealth.user
    @today = today
    @valued_on = valued_on
    @hawl_start_on = hawl_start_on
  end

  def import_if_missing
    @retry_throttled = false
    @retry_at = nil
    missing = missing_windows
    return false if missing.empty?

    enqueue(missing)
    return true if pending_for?(missing)

    attempts = Rails.cache.read_multi(*missing.map { |window| key(:attempt, window) }).values
    @retry_throttled = attempts.any?
    # Legacy claims are plain UUIDs and still expire on their original schedule.
    @retry_at = attempts.filter_map { |attempt| attempt[:retry_at] if attempt.is_a?(Hash) }.min
    false
  end

  def importing? = pending_for?(missing_windows)
  def missing? = missing_windows.any?
  def retry_throttled? = @retry_throttled == true

  private
    def family = user.family

    def currency = family.primary_currency_code

    def recent_start = @recent_start ||= self.class.recent_start(today)

    def rate_dates
      @rate_dates ||= Hash.new { |pairs, pair| pairs[pair] = Set.new }.tap do |dates|
        Zakah::MetalPrice::METALS.each_value do |code|
          next if code == currency

          dates[[ code, currency ]].merge(recent_start..today)
          dates[[ code, currency ]] << @valued_on if @valued_on < recent_start
        end

        merge_rate_dates(dates, @net_wealth.rate_windows_between(recent_start, today))
        [ @valued_on, @hawl_start_on ].compact.uniq.each do |date|
          merge_rate_dates(dates, @net_wealth.rate_windows_on(date)) if date < recent_start
        end
      end
    end

    def merge_rate_dates(dates, windows)
      windows.each do |pair, ranges|
        ranges.each { |range| dates[pair].merge(range) }
      end
    end

    # Keep a year for the hawl walk. Older import targets only need their
    # own quote lookback, even when the saved start is decades ago.
    def windows
      @windows ||= rate_dates.flat_map do |pair, dates|
        dates.group_by { |date| date < recent_start ? date..date : recent_start..today }.map do |range, needed_dates|
          [ [ *pair, range.begin - Zakah::Rates::LOOKBACK_DAYS, range.end ], needed_dates ]
        end
      end.to_h
    end

    def missing_windows
      rates = Zakah::Rates.load(rate_dates.transform_values { |dates| dates.map { |date| date..date } })
      windows.filter_map do |window, dates|
        from, to = window
        window if dates.any? { |date| rates.find_or_fetch_rate(from: from, to: to, date: date).nil? }
      end
    end

    def pending_for?(missing)
      Rails.cache.read_multi(*missing.map { |window| key(:pending, window) }).any?
    end

    def enqueue(missing)
      claimed = []
      token = SecureRandom.uuid
      missing.each do |window|
        attempt = { token: token, retry_at: Time.current.utc + RETRY_AFTER }
        next unless Rails.cache.write(key(:attempt, window), attempt, expires_in: RETRY_AFTER, unless_exist: true)

        claimed << window
        Rails.cache.write(key(:pending, window), token, expires_in: PENDING_TTL)
      end
      return if claimed.empty?

      imports = claimed.map do |window|
        from, to, start_date, end_date = window
        { from: from, to: to, start_date: start_date, end_date: end_date, pending_key: key(:pending, window) }
      end
      enqueued = Zakah::PriceHistoryImportJob.perform_later(family, imports, token)
    rescue StandardError => error
      Rails.logger.error("Zakah price history could not be queued: #{error.class}: #{error.message}")
    ensure
      unless enqueued
        claimed.each do |window|
          pending_key = key(:pending, window)
          attempt_key = key(:attempt, window)
          Rails.cache.delete(pending_key) if Rails.cache.read(pending_key) == token
          attempt = Rails.cache.read(attempt_key)
          Rails.cache.delete(attempt_key) if attempt.is_a?(Hash) && attempt[:token] == token
        end
      end
    end

    def key(kind, window) = [ "zakah_price_history", kind, *window ].join(":")
end
