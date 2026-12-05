require "test_helper"
require_relative "../../support/zakah_walk_test_helper"

class Zakah::HawlTest < ActiveSupport::TestCase
  include ZakahWalkTestHelper

  setup do
    @user = users(:family_admin)
    @day = Date.new(2026, 6, 10)
    travel_to_family_day(@user, @day)
    @hawl = Zakah::Hawl.new(@user)
  end

  test "without a setting nothing is known and nothing is saved" do
    status = assert_no_difference("ZakahSetting.count") { @hawl.status(Date.current) }

    assert_unknown status
  end

  test "a start date nobody confirmed is not used" do
    ZakahSetting.create!(user: @user, hawl_start_on: Date.new(2025, 6, 26))

    assert_unknown @hawl.status(Date.current)
  end

  test "the first day reaching nisab is proposed, including equality" do
    seed_checking_balances(@user, @day - 3 => 400, @day - 2 => 595, @day => 1000)
    seed_metal_quotes(@day - 10, @day)

    status = @hawl.status(@day)

    assert_equal @day - 2, status.found_start_on
    calendar = Zakah::Calendar.for(:umm_al_qura)
    assert_equal calendar.anniversary(@day - 2, missing_day: :last_day_of_month), status.anniversary_on
    assert_equal [ gap(:hawl_start_unconfirmed, @day - 2) ], status.gaps
    assert_nil status.confirmed_start_on
    assert_not status.complete
    assert_equal Money.new(595, "USD"), status.start_breakdown.zakatable_total
  end

  test "a valued one-day break starts the current run again" do
    seed_checking_balances(@user, @day - 5 => 400, @day - 4 => 1000, @day - 2 => 500, @day - 1 => 1200)
    seed_metal_quotes(@day - 10, @day)

    status = @hawl.status(@day)

    assert_equal @day - 1, status.found_start_on
    assert_nil status.since_at_least_on
    assert_equal Money.new(1200, "USD"), status.start_breakdown.zakatable_total
  end

  test "a missing silver quote stops the walk at the day it could not compare" do
    seed_checking_balances(@user, @day - 10 => 400, @day - 9 => 1000)
    seed_metal_quotes(@day - 10, @day, step: 1, metals: { "XAU" => 100 })
    [ @day - 9, @day - 2 ].each { |date| seed_metal_quotes(date, metals: { "XAG" => 1 }) }

    status = @hawl.status(@day)

    assert_lower_bound status, @day - 2, [
      gap(:hawl_day_unknown, @day - 3), gap(:missing_metal_quote, @day - 3, :silver)
    ]
  end

  test "the earliest recent day bounds the walk even with an older balance" do
    first = @day - 1.year
    seed_checking_balances(@user, first - 1 => 1000)
    seed_metal_quotes(first, @day)

    assert_lower_bound @hawl.status(@day), first, [ gap(:hawl_history_limit, first) ]
  end

  test "the first priced day cannot establish a crossing from an unpriced day" do
    seed_checking_balances(@user, @day - 8 => 1000)
    seed_metal_quotes(@day - 2, @day)

    assert_lower_bound @hawl.status(@day), @day - 2, [
      gap(:hawl_day_unknown, @day - 3),
      gap(:missing_metal_quote, @day - 3, :gold),
      gap(:missing_metal_quote, @day - 3, :silver)
    ]
  end

  test "the first balance bounds the walk and its gap keeps the account history date" do
    account = seed_checking_balances(@user, @day - 2 => 1000)
    seed_metal_quotes(@day - 8, @day)

    assert_lower_bound @hawl.status(@day), @day - 2, [
      gap(:hawl_day_unknown, @day - 3), gap(:before_history, @day - 2, account)
    ]
  end

  test "a valued low today has no current start or gaps" do
    seed_checking_balances(@user, @day - 2 => 1000, @day => 594)
    seed_metal_quotes(@day - 10, @day)

    status = @hawl.status(@day)

    assert status.below_nisab_today
    assert_nil status.found_start_on
    assert_nil status.confirmed_start_on
    assert_nil status.since_at_least_on
    assert_nil status.anniversary_on
    assert_empty status.gaps
  end

  test "an unsupported break rule raises even without quotes or a saved start" do
    ruling = Zakah::Madhabs::Islamweb.new.hawl
    unsupported = ruling.with(value: ruling.value.merge(break_below_nisab: :ends_only))
    Zakah::Madhabs::Islamweb.any_instance.stubs(:hawl).returns(unsupported)

    error = assert_raises(ArgumentError) { @hawl.status(@day) }
    assert_includes error.message, "unknown break_below_nisab: :ends_only"
  end

  test "visiting more days costs the same number of queries without a provider call" do
    seed_checking_balances(@user, @day - 40 => 1000)
    seed_metal_quotes(@day - 40, @day)
    Rails.stubs(:cache).returns(ActiveSupport::Cache::NullStore.new)
    @hawl.status(@day)
    ExchangeRate.expects(:find_or_fetch_rate).never

    counts = [ @day - 6, @day - 30 ].map do |first|
      Zakah::PriceHistory.stubs(:recent_start).with(@day).returns(first)
      status = nil
      queries = ActiveRecord::Base.uncached { capture_sql_queries { status = Zakah::Hawl.new(@user).status(@day) } }

      assert_equal first, status.since_at_least_on
      queries.size
    end

    assert_operator counts.first, :>, 0
    assert_equal counts.first, counts.last
  end

  test "the confirmed start date gives its Hijri anniversary" do
    confirm Date.new(2025, 6, 26)

    status = @hawl.status(Date.new(2026, 1, 1))

    assert_nil status.found_start_on
    assert_equal Date.new(2025, 6, 26), status.confirmed_start_on
    assert_equal hijri(1447, 1, 1), status.confirmed_start_hijri
    assert_equal Date.new(2026, 6, 16), status.anniversary_on
    assert_equal hijri(1448, 1, 1), status.anniversary_hijri
    assert_empty status.gaps
  end

  test "a start date found but not confirmed is ignored; a confirmed one shows" do
    setting = ZakahSetting.create!(user: @user, hawl_start_on: Date.new(2025, 6, 26))
    assert_nil @hawl.status(Date.current).confirmed_start_on

    setting.confirm_hawl_start(Date.new(2025, 6, 26))

    assert_equal Date.new(2025, 6, 26), Zakah::Hawl.new(@user.reload).status(Date.current).confirmed_start_on
  end

  test "complete from the anniversary on" do
    confirm Date.new(2025, 6, 26)

    assert_not @hawl.status(Date.new(2026, 6, 15)).complete
    assert @hawl.status(Date.new(2026, 6, 16)).complete
    assert @hawl.status(Date.new(2026, 6, 17)).complete
  end

  test "day 30 counts to the last day of a 29-day month" do
    confirm Date.new(2024, 4, 9) # 30 Ramadan 1445; Ramadan 1446 has 29 days

    status = @hawl.status(Date.new(2025, 1, 1))

    assert_equal Date.new(2025, 3, 29), status.anniversary_on
    assert_equal hijri(1446, 9, 29), status.anniversary_hijri
  end

  test "a start date outside the calendar is a gap, not an error" do
    start_on = Date.new(1900, 1, 1)
    confirm start_on
    first = Date.current - 1.year
    reader = Zakah::NetWealth.new(@user)
    actual_between = reader.method(:between)
    calls = []
    reader.define_singleton_method(:between) do |from, to, **options|
      calls << [ from, to, options.fetch(:earlier) ]
      actual_between.call(from, to, **options)
    end
    @hawl = Zakah::Hawl.new(@user, net_wealth: reader)

    status = @hawl.status(Date.current)

    assert_equal [ [ first, Date.current, start_on..start_on ] ], calls
    assert_instance_of Zakah::NetWealth::Breakdown, status.start_breakdown
    assert_equal start_on, status.confirmed_start_on
    assert_nil status.confirmed_start_hijri
    assert_nil status.anniversary_on
    assert_not status.complete
    assert_includes status.gaps, outside_gap(Date.new(1900, 1, 1))
  end

  test "an anniversary past the end of the calendar is a gap" do
    travel_to_family_day(@user, Date.new(2077, 6, 1))
    confirm Date.new(2077, 1, 1)

    status = @hawl.status(Date.current)

    assert_equal hijri(1500, 2, 6), status.confirmed_start_hijri
    assert_nil status.anniversary_on
    assert_includes status.gaps, Zakah::Gap.new(reason: :outside_calendar_range, subject: :anniversary_on)
  end

  test "history_check keeps the lines' history gaps and the accounts whose history starts later" do
    start_on = Date.new(2025, 6, 26)
    later = accounts(:depository)
    earlier = accounts(:credit_card)
    no_history = accounts(:other_asset)
    lines = [
      line(later, history_starts_on: start_on + 30, gaps: [ Zakah::Gap.new(reason: :before_history, subject: later) ]),
      line(accounts(:investment), history_starts_on: start_on + 2,
                                  gaps: [ Zakah::Gap.new(reason: :before_history, subject: accounts(:investment)) ]),
      line(earlier, history_starts_on: start_on - 30, gaps: [ Zakah::Gap.new(reason: :missing_fx_rate, subject: earlier),
                                                             Zakah::Gap.new(reason: :missing_amount) ]),
      line(no_history, history_starts_on: nil, gaps: [ Zakah::Gap.new(reason: :missing_asset_kind, subject: no_history),
                                                      Zakah::Gap.new(reason: :no_balance_history, subject: no_history) ])
    ]
    breakdown = Zakah::NetWealth::Breakdown.new(lines: lines, zakatable_total: nil, eligible_debt: nil,
                                                surplus_assets: nil, earned_interest: nil, interest_owed: nil,
                                                gaps: [ Zakah::Gap.new(reason: :missing_amount) ])

    check = Zakah::Hawl.history_check(breakdown, on: start_on)

    assert_equal %i[before_history before_history missing_fx_rate missing_asset_kind no_balance_history], check.gaps.map(&:reason)
    assert_equal [ [ later, start_on + 30 ], [ accounts(:investment), start_on + 2 ] ], check.accounts
  end

  test "history_check of a breakdown without history gaps is empty" do
    breakdown = Zakah::NetWealth::Breakdown.new(lines: [], zakatable_total: nil, eligible_debt: nil, surplus_assets: nil,
                                                earned_interest: nil, interest_owed: nil, gaps: [ Zakah::Gap.new(reason: :missing_amount) ])

    check = Zakah::Hawl.history_check(breakdown, on: Date.new(2025, 6, 26))

    assert_empty check.gaps
    assert_empty check.accounts
  end

  private
    def line(account, history_starts_on:, gaps:)
      Zakah::NetWealth::Line.new(account: account, value: nil, ruling_key: nil, treatment: nil, debt_offset: nil, gaps: gaps,
                                 history_starts_on: history_starts_on)
    end

    def confirm(date)
      ZakahSetting.create!(user: @user, hawl_start_on: date, hawl_confirmed_at: Time.current)
    end

    def hijri(year, month, day) = Zakah::HijriDate.new(year: year, month: month, day: day)

    def outside_gap(date) = Zakah::Gap.new(reason: :outside_calendar_range, subject: :hawl_start_on, on: date)

    def gap(reason, on, subject = nil) = Zakah::Gap.new(reason: reason, subject: subject, on: on)

    def assert_lower_bound(status, date, gaps)
      assert_equal date, status.since_at_least_on
      assert_nil status.found_start_on
      assert_nil status.anniversary_on
      assert_nil status.start_breakdown
      assert_equal gaps, status.gaps
    end

    def assert_unknown(status)
      assert_not status.complete
      assert_nil status.found_start_on
      assert_nil status.confirmed_start_on
      assert_nil status.confirmed_start_hijri
      assert_nil status.anniversary_on
      assert_nil status.anniversary_hijri
      assert_nil status.since_at_least_on
      assert_not status.below_nisab_today
      assert_equal [
        gap(:hawl_day_unknown, @day),
        Zakah::NetWealth::NO_ACCOUNTS_CHOSEN,
        gap(:missing_metal_quote, @day, :gold),
        gap(:missing_metal_quote, @day, :silver)
      ], status.gaps
    end
end
