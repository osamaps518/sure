require "test_helper"

# Dates are fixed in 2025 so the balance fixtures (dated around Date.current)
# don't count.
class Zakah::NetWealthTest < ActiveSupport::TestCase
  include BalanceTestHelper
  include ZakahTestHelper

  setup do
    @user = users(:family_admin)
    @subject = Zakah::NetWealth.new(@user)
  end

  test "works on a past date, line by line" do
    include_account!(@user, accounts(:depository), interest_amount: 50)
    include_account!(@user, accounts(:credit_card), interest_amount: 100)
    create_balance(account: accounts(:depository), date: Date.new(2025, 1, 1), balance: 8_000)
    create_balance(account: accounts(:depository), date: Date.new(2025, 3, 1), balance: 20_000)
    create_balance(account: accounts(:credit_card), date: Date.new(2025, 1, 1), balance: 1_000)

    result = @subject.on(Date.new(2025, 2, 1))

    assert_equal usd(7_950), result.zakatable_total
    assert_equal usd(900), result.eligible_debt
    assert_equal usd(50), result.earned_interest
    assert_equal usd(100), result.interest_owed
    assert_equal({ accounts(:depository) => :zakatable, accounts(:credit_card) => :debt },
                 result.lines.to_h { |line| [ line.account, line.role ] })
    assert_empty result.gaps
  end

  test "surplus is set against debt first; only the rest is deducted" do
    include_account!(@user, accounts(:depository))
    include_account!(@user, accounts(:loan))
    include_account!(@user, accounts(:property), asset_kind: "not_for_resale", debt_offset: "surplus")
    include_account!(@user, accounts(:vehicle), debt_offset: "personal_need")
    date = Date.new(2025, 1, 1)
    create_balance(account: accounts(:depository), date: date, balance: 30_000)
    create_balance(account: accounts(:loan), date: date, balance: 15_000)
    create_balance(account: accounts(:property), date: date, balance: 10_000)
    create_balance(account: accounts(:vehicle), date: date, balance: 25_000)

    breakdown = @subject.on(date)
    net = Zakah::Calculator.net(breakdown, rules: zakah_rules)

    assert_equal usd(10_000), breakdown.surplus_assets
    assert_equal usd(5_000), net.deductible.amount
    assert_equal usd(25_000), net.net.amount
  end

  test "an unticked account doesn't count" do
    ZakahAccountSetting.create!(user: @user, account: accounts(:depository), included: false)
    create_balance(account: accounts(:depository), date: Date.new(2025, 1, 1), balance: 8_000)

    result = @subject.on(Date.new(2025, 2, 1))

    assert_empty result.lines
    assert_equal usd(0), result.zakatable_total
  end

  test "an untagged investment makes it incomplete, and the net unknown" do
    include_account!(@user, accounts(:investment))
    create_balance(account: accounts(:investment), date: Date.new(2025, 1, 1), balance: 8_000)

    breakdown = @subject.on(Date.new(2025, 2, 1))

    assert_equal [ Zakah::Gap.new(reason: :asset_kind_missing, subject: accounts(:investment)) ], breakdown.gaps
    assert_nil Zakah::Calculator.net(breakdown, rules: zakah_rules).net.amount
  end

  test "between reads each day from one shared ledger" do
    include_account!(@user, accounts(:depository))
    create_balance(account: accounts(:depository), date: Date.new(2025, 1, 2), balance: 500)
    from = Date.new(2025, 1, 1)

    results = @subject.between(from, from + 2)

    assert_equal [ from, from + 1, from + 2 ], results.keys
    assert_equal [ usd(0), usd(500), usd(500) ], results.values.map(&:zakatable_total)
  end

  test "a ledger passed in is used for every date" do
    include_account!(@user, accounts(:depository))
    ledger = Zakah::Ledger.new(@user, today: Date.new(2025, 6, 30), window_days: 30)
    subject = Zakah::NetWealth.new(@user, ledger: ledger)

    assert_equal usd(0), subject.on(Date.new(2025, 6, 15)).zakatable_total
    assert_raises(ArgumentError) { subject.on(Date.new(2025, 1, 1)) }
  end
end
