require "test_helper"
require_relative "../../support/zakah_walk_test_helper"

class Zakah::ReportTest < ActiveSupport::TestCase
  include ZakahWalkTestHelper

  test "confirmation changes the valuation from today to the completed anniversary" do
    user = users(:family_admin)
    travel_to_family_day(user, HAWL_TODAY)
    seed_anniversary_example(user)

    proposed = Zakah::Report.new(user)
    assert_equal :incomplete, proposed.result.status
    assert_equal HAWL_START_ON, proposed.hawl.found_start_on
    assert_equal HAWL_TODAY, proposed.valued_on
    assert_equal Money.new(30_000, "USD"), proposed.net.net.amount
    assert_includes proposed.result.gaps.map(&:reason), :hawl_start_unconfirmed

    assert user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)
    confirmed = Zakah::Report.new(user)
    assert_equal HAWL_ANNIVERSARY_ON, confirmed.valued_on
    assert_equal Money.new(20_000, "USD"), confirmed.net.net.amount
    assert_equal :due, confirmed.result.status
    assert_equal Money.new(500, "USD"), confirmed.result.due
  end

  test "a completed hawl is saved once and the next hawl starts at its anniversary" do
    user = users(:family_admin)
    travel_to_family_day(user, HAWL_TODAY)
    seed_anniversary_example(user)
    user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)

    report = Zakah::Report.new(user, roll_over: true)

    assert_equal [ HAWL_ANNIVERSARY_ON ], report.years.map(&:anniversary_on)
    assert_equal Money.new(500, "USD"), report.years.first.due
    assert_equal HAWL_ANNIVERSARY_ON, report.hawl.confirmed_start_on
    assert_not report.hawl.complete
    assert_equal HAWL_START_ON, user.zakah_setting.reload.hawl_start_on

    assert_equal report.years.first, report.last_year.year
    assert_equal HAWL_START_ON, report.last_year.hawl.confirmed_start_on
    assert_equal :due, report.last_year.result.status
    assert_equal Money.new(500, "USD"), report.last_year.result.due
    assert_equal Money.new(20_000, "USD"), report.last_year.net.net.amount

    assert_no_difference -> { user.zakah_years.count } do
      Zakah::Report.new(user, roll_over: true)
    end
  end

  test "returning after two anniversaries saves each year once" do
    user = users(:family_admin)
    today = Date.new(2027, 6, 7)
    travel_to_family_day(user, today)
    seed_anniversary_example(user, through: today)
    user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)

    report = Zakah::Report.new(user, roll_over: true)

    assert_equal [ Date.new(2027, 6, 6), HAWL_ANNIVERSARY_ON ], report.years.map(&:anniversary_on)
    assert_equal [ Money.new(750, "USD"), Money.new(500, "USD") ], report.years.map(&:due)
    assert_equal Date.new(2027, 6, 6), report.hawl.confirmed_start_on
    assert_equal Date.new(2027, 6, 6), report.last_year.year.anniversary_on
    assert_equal HAWL_ANNIVERSARY_ON, report.last_year.hawl.confirmed_start_on
    assert_equal Money.new(750, "USD"), report.last_year.result.due

    assert_no_difference -> { user.zakah_years.count } do
      Zakah::Report.new(user, roll_over: true)
    end
  end

  test "the assistant's read-only report saves no years" do
    user = users(:family_admin)
    travel_to_family_day(user, HAWL_TODAY)
    seed_anniversary_example(user)
    user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)

    report = Zakah::Report.new(user)

    assert report.hawl.complete
    assert_empty user.zakah_years
    assert_nil report.last_year
  end
end
