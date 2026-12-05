require "test_helper"

class Zakah::PriceHistoryTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include BalanceTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @currency = @family.primary_currency_code
    @today = Date.new(2026, 12, 4)
    @recent_start = @today - 1.year
    @lookback = Zakah::Rates::LOOKBACK_DAYS
    Balance.delete_all
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
  end

  test "a hawl start in 1900 only adds a lookback window for the missing start-date FX" do
    start_on = Date.new(1900, 1, 1)
    account = accounts(:depository)
    account.update_columns(currency: "EUR")
    ZakahAccountSetting.create!(user: @user, account: account, included: true)
    create_balance(account: account, date: start_on, balance: 500)
    create_balance(account: account, date: @today, balance: 500)
    cover_pair("EUR", from: @recent_start)

    assert_imports([ recent_import("XAU"), recent_import("XAG"), [ "EUR", @currency, start_on - @lookback, start_on ] ]) do
      assert history(hawl_start_on: start_on).import_if_missing
    end
  end

  test "an excluded account's foreign currency does not trigger imports" do
    account = accounts(:depository)
    account.update_columns(currency: "EUR")
    ZakahAccountSetting.create!(user: @user, account: account, included: false)
    create_balance(account: account, date: @today, balance: 500)
    cover_metals

    assert_not history.missing?
    assert_no_enqueued_jobs { assert_not history.import_if_missing }
  end

  test "a holding in a ticked account needs FX on the carried balance date" do
    account = accounts(:investment)
    row_date = @today - 10
    ZakahAccountSetting.create!(user: @user, account: account, included: true, asset_kind: "trading")
    create_balance(account: account, date: row_date, balance: 500)
    Holding.create!(account: account, security: securities(:aapl), date: row_date, qty: 1, price: 100, amount: 100, currency: "GBP")
    cover_metals
    rate("GBP", @today)

    assert_imports([ recent_import("GBP") ]) { assert history.import_if_missing }
    rate("GBP", row_date - @lookback)
    assert_not history.missing?
  end

  test "foreign cash in a cash-only account needs both currency targets" do
    account = accounts(:investment)
    row_date = @today - 10
    account.update_columns(currency: "EUR")
    ZakahAccountSetting.create!(user: @user, account: account, included: true, asset_kind: "long_term_fixed")
    create_balance(account: account, date: row_date, balance: 500)
    Holding.create!(account: account, security: Security.cash_for(account, currency: "GBP"), date: row_date,
                    qty: 100, price: 1, amount: 100, currency: "GBP")
    cover_metals
    cover_pair("EUR", from: row_date)
    rate("GBP", row_date)

    subject = history
    assert_imports([ recent_import("GBP", "EUR"), recent_import("GBP") ]) { assert subject.import_if_missing }

    ExchangeRate.create!(from_currency: "GBP", to_currency: "EUR", date: row_date, rate: 2)
    assert subject.missing?
    cover_pair("GBP", from: row_date, except: [ row_date ])
    assert_not history.missing?
  end

  test "no rates at all is missing, and the page queues one import" do
    subject = history

    assert subject.missing?
    assert_imports([ recent_import("XAU"), recent_import("XAG") ]) do
      assert subject.import_if_missing
    end
    assert subject.importing?

    assert_no_enqueued_jobs { assert history.import_if_missing }
  end

  test "quotes every sixth day cover the entire recent year" do
    cover_metals

    assert_not history.missing?
    assert_no_enqueued_jobs { assert_not history.import_if_missing }
  end

  test "an interior silver gap triggers only a silver import" do
    omitted = @recent_start + 60
    cover_pair("XAU", from: @recent_start)
    cover_pair("XAG", from: @recent_start, except: [ omitted ])

    assert_imports([ recent_import("XAG") ]) { assert history.import_if_missing }
    rate("XAG", omitted)
    assert_not history.missing?
  end

  test "foreign cash only needs rates from its first balance, including the middle of that period" do
    account = accounts(:depository)
    account.update_columns(currency: "EUR")
    ZakahAccountSetting.create!(user: @user, account: account, included: true)
    first_row = @recent_start + 180
    create_balance(account: account, date: first_row, balance: 500)
    omitted = first_row + 30
    cover_metals
    cover_pair("EUR", from: first_row, except: [ omitted ])

    assert_imports([ recent_import("EUR") ]) { assert history.import_if_missing }
    rate("EUR", omitted)
    assert_not history.missing?
  end

  test "the first recent day needs a usable prior quote" do
    cover_pair("XAG", from: @recent_start)
    cover_pair("XAU", from: @recent_start + 1)

    assert history.missing?
    rate("XAU", @recent_start - @lookback)
    assert_not history.missing?
  end

  test "the last recent day needs a usable prior quote" do
    cover_pair("XAU", from: @recent_start)
    (@recent_start..(@today - @lookback - 1)).each { |day| rate("XAG", day) }

    assert history.missing?
    rate("XAG", @today)
    assert_not history.missing?
  end

  test "a gap on an anniversary inside the recent year is missing" do
    valued_on = @today - 40
    hole = (valued_on - @lookback)..valued_on
    cover_pair("XAU", from: @recent_start)
    (@recent_start..@today).each { |day| rate("XAG", day) unless hole.cover?(day) }

    assert_imports([ recent_import("XAG") ]) { assert history(valued_on: valued_on).import_if_missing }
    rate("XAG", hole.begin)
    assert_not history(valued_on: valued_on).missing?
  end

  test "an anniversary earlier than the recent window gets its own metal quotes" do
    valued_on = @today - 2.years
    assert_imports([ recent_import("XAU"), recent_import("XAG") ]) { assert history.import_if_missing }

    expected = %w[XAU XAG].map { |code| [ code, @currency, valued_on - @lookback, valued_on ] }
    assert_imports(expected) { assert history(valued_on: valued_on).import_if_missing }
  end

  test "one user's pending pair does not block another user's missing pair" do
    member = users(:family_member)
    { @user => [ accounts(:depository), "EUR" ], member => [ accounts(:investment), "GBP" ] }.each do |user, (account, code)|
      account.update_columns(owner_id: user.id, currency: code)
      ZakahAccountSetting.create!(user: user, account: account, included: true)
      create_balance(account: account, date: @today, balance: 500)
    end
    investment = accounts(:investment)
    investment.holdings.where(date: @today).delete_all
    Holding.create!(account: investment, security: securities(:aapl), date: @today,
                    qty: 1, price: 100, amount: 100, currency: "USD")
    cover_metals

    assert_imports([ recent_import("EUR") ]) { assert history.import_if_missing }
    member_history = history(user: member)
    assert_not member_history.importing?
    assert_imports([ recent_import("GBP"), recent_import("USD", "GBP") ]) { assert member_history.import_if_missing }
    assert member_history.importing?
  end

  test "after an import that couldn't fill the range, the page waits before trying again" do
    freeze_time
    subject = history
    ExchangeRate.stubs(:import_provider_rates).returns(0)
    perform_enqueued_jobs(only: Zakah::PriceHistoryImportJob) { subject.import_if_missing }

    assert_no_enqueued_jobs { assert_not subject.import_if_missing }
    assert_not subject.importing?
    assert subject.retry_throttled?
    assert_equal Time.current + Zakah::PriceHistory::RETRY_AFTER, subject.retry_at
  end

  test "an expired pending marker shows the original deadline and allows one new claim after it" do
    freeze_time
    deadline = Time.current + Zakah::PriceHistory::RETRY_AFTER
    assert_enqueued_jobs(1) { assert history.import_if_missing }

    travel Zakah::PriceHistory::PENDING_TTL + 1.second
    2.times do
      subject = history
      assert_no_enqueued_jobs { assert_not subject.import_if_missing }
      assert subject.retry_throttled?
      assert_equal deadline, subject.retry_at
      travel 1.hour
    end

    travel_to deadline + 1.second
    assert_enqueued_jobs(1) { assert history.import_if_missing }
    assert_no_enqueued_jobs { assert history.import_if_missing }
  end

  test "retry timing uses only missing windows and preparing takes precedence" do
    freeze_time
    first_deadline = Time.current + 2.hours
    second_deadline = Time.current + Zakah::PriceHistory::RETRY_AFTER
    Rails.cache.write(recent_cache_key(:attempt, "XAU"), { token: "earlier", retry_at: first_deadline }, expires_in: 2.hours)

    subject = history
    assert_imports([ recent_import("XAG") ]) { assert subject.import_if_missing }
    assert_not subject.retry_throttled?

    travel Zakah::PriceHistory::PENDING_TTL + 1.second
    assert_no_enqueued_jobs { assert_not subject.import_if_missing }
    assert_equal first_deadline, subject.retry_at

    cover_pair("XAU", from: @recent_start)
    Rails.cache.write(recent_cache_key(:pending, "XAU"), "earlier", expires_in: Zakah::PriceHistory::PENDING_TTL)

    assert_no_enqueued_jobs { assert_not subject.import_if_missing }
    assert_equal second_deadline, subject.retry_at

    cover_pair("XAG", from: @recent_start)

    assert_no_enqueued_jobs { assert_not subject.import_if_missing }
    assert_not subject.retry_throttled?
    assert_nil subject.retry_at
  end

  test "legacy UUID attempts are throttled without a known deadline until they expire" do
    freeze_time
    cover_pair("XAG", from: @recent_start)
    Rails.cache.write(recent_cache_key(:attempt, "XAU"), "legacy", expires_in: 1.hour)

    subject = history
    assert_no_enqueued_jobs { assert_not subject.import_if_missing }
    assert subject.retry_throttled?
    assert_nil subject.retry_at
    assert_equal "legacy", Rails.cache.read(recent_cache_key(:attempt, "XAU"))

    travel 1.hour + 1.second
    assert_enqueued_jobs(1) { assert subject.import_if_missing }
  end

  test "queue rejection or an enqueue exception releases pending and retry markers" do
    Zakah::PriceHistoryImportJob.expects(:perform_later).times(3)
      .returns(false).then.raises(ActiveJob::EnqueueError).then.returns(Zakah::PriceHistoryImportJob.new)

    2.times do
      subject = history
      assert_not subject.import_if_missing
      assert_not subject.importing?
      assert_not subject.retry_throttled?
    end
    assert history.import_if_missing
    assert history.importing?
  end

  test "queue rejection keeps a replacement claim owned by another token" do
    pending_key = recent_cache_key(:pending, "XAU")
    attempt_key = recent_cache_key(:attempt, "XAU")
    other_attempt = { token: "new claim", retry_at: Time.current + Zakah::PriceHistory::RETRY_AFTER }
    Zakah::PriceHistoryImportJob.expects(:perform_later).with do
      Rails.cache.write(pending_key, "new claim")
      Rails.cache.write(attempt_key, other_attempt)
      true
    end.returns(false)

    assert history.import_if_missing

    assert_equal "new claim", Rails.cache.read(pending_key)
    assert_equal other_attempt, Rails.cache.read(attempt_key)
    assert_nil Rails.cache.read(recent_cache_key(:pending, "XAG"))
    assert_nil Rails.cache.read(recent_cache_key(:attempt, "XAG"))
  end

  private
    def history(user: @user, **dates)
      Zakah::PriceHistory.new(Zakah::NetWealth.new(user), today: @today, **dates)
    end

    def rate(code, date) = ExchangeRate.create!(from_currency: code, to_currency: @currency, date: date, rate: 2)

    def recent_import(from, to = @currency) = [ from, to, @recent_start - @lookback, @today ]

    def recent_cache_key(kind, from) = [ "zakah_price_history", kind, *recent_import(from) ].join(":")

    def cover_pair(code, from:, except: [])
      from.step(@today, @lookback + 1) { |day| rate(code, day) unless except.include?(day) }
    end

    def cover_metals
      %w[XAU XAG].each { |code| cover_pair(code, from: @recent_start) }
    end

    def assert_imports(expected, &block)
      args_match = ->(args) do
        family, imports = args
        family == @family && imports.map { |request| request.values_at(:from, :to, :start_date, :end_date) }.sort == expected.sort
      end
      assert_enqueued_with(job: Zakah::PriceHistoryImportJob, args: args_match, &block)
    end
end
