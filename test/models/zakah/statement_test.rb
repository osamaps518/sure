require "test_helper"
require_relative "../../support/zakah_walk_test_helper"

class Zakah::StatementTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ZakahWalkTestHelper

  setup do
    @user = users(:family_admin)
    travel_to_family_day(@user, HAWL_TODAY)
  end

  test "a completed hawl gives the zakah due from the wealth and nisab of its anniversary" do
    seed_anniversary_example(@user)
    @user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)

    statement = Zakah::Statement.new(@user)

    assert_equal HAWL_TODAY, statement.today
    assert_equal HAWL_START_ON, statement.hawl.confirmed_start_on
    assert_equal HAWL_ANNIVERSARY_ON, statement.hawl.anniversary_on
    assert_equal Money.new(20_000, "USD"), statement.breakdown.zakatable_total
    assert_equal Money.new(20_000, "USD"), statement.net.net.amount
    assert_equal Money.new(595, "USD"), statement.nisab.threshold
    assert_equal :silver, statement.nisab.basis
    assert_equal :at_or_above_nisab, statement.comparison.status
    assert_equal :due, statement.result.status
    assert_equal Money.new(500, "USD"), statement.result.due
    assert_equal [ accounts(:depository) ], statement.counted_lines.map(&:account)
    assert_empty statement.uncounted_lines
    assert_empty statement.hawl_history.accounts
  end

  test "it gives the figures the hawl walk and calculator give on their own" do
    seed_anniversary_example(@user)
    @user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)
    rules = @user.zakah_setting_or_default.rules
    hawl = Zakah::Hawl.new(@user).status(HAWL_TODAY)
    net = Zakah::Calculator.net(hawl.valuation_breakdown, rules: rules)
    comparison = Zakah::Calculator.compare(net: net.net, nisab: hawl.valuation_nisab)

    statement = Zakah::Statement.new(@user)

    assert_equal hawl, statement.hawl
    assert_equal net, statement.net
    assert_equal comparison, statement.comparison
    assert_equal Zakah::Calculator.result(hawl: hawl, comparison: comparison, net: net.net, rules: rules), statement.result
  end

  test "only queues missing price history when asked" do
    assert_no_enqueued_jobs(only: Zakah::PriceHistoryImportJob) do
      assert_not Zakah::Statement.new(@user).preparing_prices?
    end

    assert_enqueued_with(job: Zakah::PriceHistoryImportJob) { Zakah::Statement.new(@user, import_prices: true) }
  end

  test "an asset that isn't zakatable is left out of the counted accounts" do
    ZakahAccountSetting.create!(user: @user, account: accounts(:depository), included: true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:vehicle), included: true)

    statement = Zakah::Statement.new(@user)

    assert_equal [ accounts(:depository) ], statement.counted_lines.map(&:account)
    assert_equal [ accounts(:vehicle) ], statement.uncounted_lines.map(&:account)
  end

  test "reading the statement creates no zakah setting" do
    assert_no_difference("ZakahSetting.count") { Zakah::Statement.new(@user) }
  end
end
