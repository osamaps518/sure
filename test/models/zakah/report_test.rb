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
end
