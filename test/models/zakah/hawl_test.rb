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
    ruling = Zakah::Madhabs::Maliki.new.hawl
    unsupported = ruling.with(value: ruling.value.merge(break_below_nisab: :ends_only))
    Zakah::Madhabs::Maliki.any_instance.stubs(:hawl).returns(unsupported)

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

  test "the next anniversary is reached one Hijri year after the first" do
    confirm Date.new(2025, 6, 26)

    assert_not @hawl.status(Date.new(2026, 6, 15)).next_anniversary_reached
    assert_not @hawl.status(Date.new(2026, 6, 16)).next_anniversary_reached
    assert_not @hawl.status(Date.new(2027, 6, 5)).next_anniversary_reached
    assert @hawl.status(Date.new(2027, 6, 6)).next_anniversary_reached # 1 Muharram 1449
  end

  test "the first valued low resets the saved date and proposes the proven restart" do
    start = HAWL_START_ON
    today = start + 5
    travel_to_family_day(@user, today)
    setting = seed_confirmed_balances(start + 2 => 400, start + 3 => 1200)
    saved = setting.attributes.slice("hawl_start_on", "hawl_confirmed_at")
    seed_metal_quotes(start - 1, today)

    status = @hawl.status(today)

    assert_drop status, on: start + 2, net: 400
    assert_nil status.confirmed_start_on
    assert_nil status.confirmed_start_hijri
    assert_equal start + 3, status.found_start_on
    assert_equal Money.new(1200, "USD"), status.start_breakdown.zakatable_total
    assert_equal Date.new(2026, 6, 19), status.anniversary_on
    assert_not status.complete
    assert_equal [ gap(:hawl_start_unconfirmed, start + 3) ], status.gaps
    assert_equal saved, setting.reload.attributes.slice("hawl_start_on", "hawl_confirmed_at")
  end

  test "a dip below nisab with wealth left resets under Maliki but not under Hanafi" do
    start = HAWL_START_ON
    today = start + 5
    travel_to_family_day(@user, today)
    setting = seed_confirmed_balances(start + 2 => 400, start + 3 => 1200)
    seed_metal_quotes(start - 1, today)

    assert_drop @hawl.status(today), on: start + 2, net: 400

    setting.update!(madhab: "hanafi")
    status = Zakah::Hawl.new(@user.reload).status(today)

    assert_nil status.reset
    assert_equal start, status.confirmed_start_on
    assert_not status.below_nisab_today
  end

  test "under Hanafi a day with nothing left resets the hawl" do
    start = HAWL_START_ON
    today = start + 5
    travel_to_family_day(@user, today)
    seed_confirmed_balances(start + 2 => 0, start + 3 => 1200).update!(madhab: "hanafi")
    seed_metal_quotes(start - 1, today)

    status = Zakah::Hawl.new(@user.reload).status(today)

    assert_drop status, on: start + 2, net: 0
    assert_equal start + 3, status.found_start_on
  end

  test "under Hanafi a history all below nisab with wealth left is below nisab today" do
    first = @day - 1.year
    seed_checking_balances(@user, first - 1 => 400)
    seed_metal_quotes(first, @day)
    ZakahSetting.create!(user: @user, madhab: "hanafi")

    status = Zakah::Hawl.new(@user.reload).status(@day)

    assert status.below_nisab_today
    assert_nil status.found_start_on
    assert_nil status.since_at_least_on
    assert_nil status.anniversary_on
    assert_empty status.gaps
    assert_equal :below_nisab, result_of(status).status
  end

  test "under Hanafi lows back to an unknown day are below nisab today" do
    seed_checking_balances(@user, @day - 8 => 400)
    seed_metal_quotes(@day - 2, @day)
    ZakahSetting.create!(user: @user, madhab: "hanafi")

    status = Zakah::Hawl.new(@user.reload).status(@day)

    assert status.below_nisab_today
    assert_nil status.found_start_on
    assert_nil status.since_at_least_on
    assert_empty status.gaps
  end

  test "under Hanafi a low today passes back to the start it doesn't break" do
    seed_checking_balances(@user, @day - 6 => 0, @day - 5 => 1000, @day - 2 => 400)
    seed_metal_quotes(@day - 10, @day)
    ZakahSetting.create!(user: @user, madhab: "hanafi")

    status = Zakah::Hawl.new(@user.reload).status(@day)

    assert_equal @day - 5, status.found_start_on
    assert_not status.below_nisab_today
    assert_equal [ gap(:hawl_start_unconfirmed, @day - 5) ], status.gaps
  end

  test "under Hanafi a low on the anniversary keeps the hawl but no zakah is due" do
    today = HAWL_ANNIVERSARY_ON
    travel_to_family_day(@user, today)
    seed_confirmed_balances(HAWL_START_ON + 2 => 400, HAWL_START_ON + 3 => 1200, today => 400).update!(madhab: "hanafi")
    seed_metal_quotes(HAWL_START_ON - 1, today)

    status = Zakah::Hawl.new(@user.reload).status(today)

    assert_nil status.reset
    assert_equal HAWL_START_ON, status.confirmed_start_on
    assert status.complete
    assert_equal :below_nisab, result_of(status).status
  end

  test "under Hanafi a found start with a low on its anniversary makes no zakah due" do
    today = HAWL_ANNIVERSARY_ON
    travel_to_family_day(@user, today)
    seed_checking_balances(@user, HAWL_START_ON - 1 => 0, HAWL_START_ON => 1000, today => 400)
    seed_metal_quotes(HAWL_START_ON - 1, today)
    ZakahSetting.create!(user: @user, madhab: "hanafi")

    status = Zakah::Hawl.new(@user.reload).status(today)

    assert_equal HAWL_START_ON, status.found_start_on
    assert_equal today, status.anniversary_on
    assert_not status.below_nisab_today
    assert_not_equal :due, result_of(status).status
  end

  test "an unvalued day does not break a confirmed hawl" do
    start = HAWL_START_ON
    today = start + 9
    travel_to_family_day(@user, today)
    seed_confirmed_balances
    seed_quotes_with_hole_after_start(today)

    status = @hawl.status(today)

    assert_equal start, status.confirmed_start_on
    assert_equal HAWL_ANNIVERSARY_ON, status.anniversary_on
    assert_not status.complete
    assert_nil status.reset
    assert_nil status.since_at_least_on
    assert_empty status.gaps
  end

  test "a quote gap blocking discovery cannot hide an earlier valued low" do
    start = HAWL_START_ON
    today = start + 9
    travel_to_family_day(@user, today)
    seed_confirmed_balances(start + 2 => 400, start + 3 => 1200)
    seed_quotes_with_hole_after_start(today)

    status = @hawl.status(today)

    assert_drop status, on: start + 2, net: 400
    assert_nil status.confirmed_start_on
    assert_lower_bound status, start + 7, [
      gap(:hawl_day_unknown, start + 6), gap(:missing_metal_quote, start + 6, :silver)
    ]
  end

  test "a drop after the anniversary cannot cancel the anniversary amount" do
    today = HAWL_ANNIVERSARY_ON + 1
    travel_to_family_day(@user, today)
    seed_confirmed_balances(HAWL_ANNIVERSARY_ON => 20_000, today => 400)
    seed_metal_quotes(HAWL_START_ON - 1, today)

    status = @hawl.status(today)

    assert_equal HAWL_START_ON, status.confirmed_start_on
    assert_nil status.reset
    assert status.complete
    assert_not status.below_nisab_today
    assert_equal HAWL_ANNIVERSARY_ON, status.anniversary_on
    assert_500_due status
  end

  test "a low on the anniversary prevents completion" do
    today = HAWL_ANNIVERSARY_ON
    travel_to_family_day(@user, today)
    seed_confirmed_balances(today => 400)
    seed_metal_quotes(HAWL_START_ON - 1, today)

    status = @hawl.status(today)

    assert_drop status, on: today, net: 400
    assert status.below_nisab_today
    assert_not status.complete
    assert_nil status.found_start_on
    assert_nil status.anniversary_on
  end

  test "a low on the entered day alone does not reset it" do
    start = HAWL_START_ON
    today = start + 1
    travel_to_family_day(@user, today)
    seed_confirmed_balances(start => 400, today => 1000)
    seed_metal_quotes(start - 1, today)

    status = @hawl.status(today)

    assert_equal start, status.confirmed_start_on
    assert_nil status.reset
    assert_nil status.found_start_on
  end

  test "a stored low in an old first year resets the confirmation despite a recent crossing" do
    start = HAWL_START_ON
    today = Date.new(2028, 6, 17)
    travel_to_family_day(@user, today)
    seed_confirmed_balances(start + 2 => 400, start + 3 => 1200, today - 3 => 400, today - 2 => 1200)
    seed_old_and_recent_quotes(today)

    status = @hawl.status(today)

    assert_drop status, on: start + 2, net: 400
    assert_equal today - 2, status.found_start_on
    assert_nil status.confirmed_start_on
    assert_not status.complete
    assert_equal Money.new(1200, "USD"), status.valuation_breakdown.zakatable_total
  end

  test "an old completed hawl survives unknown days and a later low" do
    today = Date.new(2028, 6, 17)
    travel_to_family_day(@user, today)
    seed_confirmed_balances(HAWL_ANNIVERSARY_ON => 20_000, today - 3 => 400, today - 2 => 1200)
    seed_old_and_recent_quotes(today)

    status = @hawl.status(today)

    assert_equal HAWL_START_ON, status.confirmed_start_on
    assert_nil status.reset
    assert_nil status.found_start_on
    assert status.complete
    assert status.next_anniversary_reached
    assert_empty status.gaps
    assert_500_due status
  end

  test "the first-year check cannot reset on a row after today" do
    start = HAWL_START_ON
    today = start + 5
    travel_to_family_day(@user, today)
    seed_confirmed_balances(start + 6 => 400, start + 7 => 1200)
    seed_metal_quotes(start - 1, start + 7)

    status = @hawl.status(today)

    assert_equal start, status.confirmed_start_on
    assert_nil status.reset
  end

  test "the reset names the earliest low and the proposal follows the latest low" do
    start = HAWL_START_ON
    today = start + 7
    travel_to_family_day(@user, today)
    seed_confirmed_balances(start + 2 => 400, start + 3 => 1200, start + 4 => 500, start + 5 => 1000)
    seed_metal_quotes(start - 1, today)

    status = @hawl.status(today)

    assert_drop status, on: start + 2, net: 400
    assert_equal start + 5, status.found_start_on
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
    seed_checking_balances(@user, @day - 1 => 1000, @day => 400)
    seed_metal_quotes(@day - 1, @day)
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
    assert_equal Money.new(400, "USD"), status.valuation_breakdown.zakatable_total
    assert_nil status.reset
    assert_not status.below_nisab_today
    assert_includes status.gaps, outside_gap(start_on)
  end

  test "an anniversary past the end of the calendar is a gap" do
    travel_to_family_day(@user, Date.new(2077, 6, 1))
    confirm Date.new(2077, 1, 1)

    status = @hawl.status(Date.current)

    assert_nil status.reset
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

    def seed_confirmed_balances(extra = {})
      start = HAWL_START_ON
      seed_checking_balances(@user, { start - 1 => 400, start => 1000 }.merge(extra))
      confirm(start)
    end

    def seed_quotes_with_hole_after_start(today)
      start = HAWL_START_ON
      seed_metal_quotes(start - 1, today, step: 1, metals: { "XAU" => 100 })
      [ start - 1, start, start + 7 ].each { |date| seed_metal_quotes(date, metals: { "XAG" => 1 }) }
    end

    def seed_old_and_recent_quotes(today)
      [ HAWL_START_ON, HAWL_START_ON + 2, HAWL_ANNIVERSARY_ON ].each { |date| seed_metal_quotes(date) }
      seed_metal_quotes(today - 1.year, today)
    end

    def assert_drop(status, on:, net:)
      assert_equal HAWL_START_ON, status.reset&.start_on
      assert_equal on, status.reset.on
      assert_equal Money.new(net, "USD"), status.reset.net
      assert_equal Money.new(595, "USD"), status.reset.nisab
    end

    def assert_500_due(status)
      result = result_of(status)

      assert_equal :due, result.status
      assert_equal Money.new(500, "USD"), result.due
    end

    def result_of(status)
      rules = @user.zakah_setting_or_default.rules
      net = Zakah::Calculator.net(status.valuation_breakdown, rules: rules).net
      comparison = Zakah::Calculator.compare(net: net, nisab: status.valuation_nisab)
      Zakah::Calculator.result(hawl: status, comparison: comparison, net: net, rules: rules)
    end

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
