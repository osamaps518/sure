require "test_helper"

# Values come from stored rows only. Dates are fixed in mid-2025 so the
# fixtures (dated around Date.current) fall outside every window here.
class Zakah::LedgerTest < ActiveSupport::TestCase
  include BalanceTestHelper
  include ZakahTestHelper

  TODAY = Date.new(2025, 6, 30)

  setup do
    @user = users(:family_admin)
    @depository = accounts(:depository)
    include_account!(@user, @depository)
  end

  test "a past date reads the latest balance on or before it" do
    create_balance(account: @depository, date: Date.new(2025, 1, 1), balance: 1_000)
    create_balance(account: @depository, date: Date.new(2025, 3, 1), balance: 3_000)

    assert_equal usd(1_000), ledger.account_values(@depository, Date.new(2025, 2, 15)).total
    assert_equal usd(3_000), ledger.account_values(@depository, Date.new(2025, 6, 1)).total
  end

  test "the row before the window gives the window's first days their value" do
    create_balance(account: @depository, date: Date.new(2024, 1, 1), balance: 2_000)

    assert_equal usd(2_000), Zakah::Ledger.new(@user, today: TODAY).account_values(@depository, TODAY).total
  end

  test "before an account's first row it holds nothing, and history_starts says so" do
    create_balance(account: @depository, date: Date.new(2025, 3, 1), balance: 3_000)

    assert_equal usd(0), ledger.account_values(@depository, Date.new(2025, 2, 1)).total
    assert_includes ledger.history_starts, [ @depository, Date.new(2025, 3, 1) ]
  end

  test "a date outside the window raises instead of reading what wasn't loaded" do
    assert_raises(ArgumentError) { ledger.account_values(@depository, TODAY + 1) }
    assert_raises(ArgumentError) { ledger.account_values(@depository, TODAY - 366) }
  end

  test "walking the window runs no query per day" do
    create_balance(account: @depository, date: Date.new(2025, 1, 1), balance: 1_000)
    walk = ledger
    walk.account_values(@depository, TODAY)

    assert_no_queries do
      (TODAY - 60..TODAY).each { |date| walk.account_values(@depository, date) }
    end
  end

  test "converts at the stored rate on or before the date" do
    eur = eur_account
    create_balance(account: eur, date: Date.new(2025, 1, 1), balance: 100)
    store_rate!("EUR", "USD", Date.new(2025, 5, 28), 1.10)

    assert_equal usd(110), ledger.account_values(eur, Date.new(2025, 6, 1)).total
  end

  test "a rate older than the limit is a gap, never 1:1" do
    eur = eur_account
    create_balance(account: eur, date: Date.new(2025, 1, 1), balance: 100)
    store_rate!("EUR", "USD", Date.new(2025, 5, 1), 1.10)

    values = ledger.account_values(eur, Date.new(2025, 6, 1))
    assert_nil values.total
    assert_nil values.interest
    assert_equal [ Zakah::Gap.new(reason: :missing_fx_rate, subject: "EUR", on: Date.new(2025, 6, 1)) ], values.gaps
  end

  test "a rate dated after the valuation date is never used" do
    eur = eur_account
    create_balance(account: eur, date: Date.new(2025, 1, 1), balance: 100)
    store_rate!("EUR", "USD", Date.new(2025, 6, 2), 1.10)

    assert_nil ledger.account_values(eur, Date.new(2025, 6, 1)).total
  end

  test "crosses through USD when there's no direct rate" do
    @user.family.update!(currency: "EUR")
    gbp = foreign_account("GBP")
    create_balance(account: gbp, date: Date.new(2025, 1, 1), balance: 100)
    store_rate!("GBP", "USD", Date.new(2025, 6, 1), 1.25)
    store_rate!("USD", "EUR", Date.new(2025, 5, 30), 0.8)

    assert_equal Money.new(100, "EUR"), ledger.account_values(gbp, Date.new(2025, 6, 1)).total
  end

  test "interest is converted with the balance" do
    eur = eur_account
    ZakahAccountSetting.find_by!(user: @user, account: eur).update!(interest_amount: 10)
    create_balance(account: eur, date: Date.new(2025, 1, 1), balance: 100)
    store_rate!("EUR", "USD", Date.new(2025, 6, 1), 1.5)

    assert_equal usd(15), ledger.account_values(eur, Date.new(2025, 6, 1)).interest
  end

  test "only ticked accounts the user can still open are included" do
    member = users(:family_member) # the depository fixture is shared with this user
    include_account!(member, @depository)
    ZakahAccountSetting.create!(user: member, account: accounts(:credit_card), included: false)
    assert_equal [ @depository ], Zakah::Ledger.new(member, today: TODAY).included_accounts

    @depository.account_shares.where(user: member).destroy_all
    assert_empty Zakah::Ledger.new(member, today: TODAY).included_accounts
  end

  test "long-term shares: cash is the balance less the holdings, even when the provider sent it all as cash" do
    investment = long_term_investment
    create_balance(account: investment, date: Date.new(2025, 6, 1), balance: 10_000, cash_balance: 10_000)
    holding!(investment, Date.new(2025, 6, 1), amount: 7_000, currency: "USD")

    values = ledger.account_values(investment, Date.new(2025, 6, 1))
    assert_equal usd(10_000), values.total
    assert_equal usd(3_000), values.cash
  end

  test "long-term shares: a foreign-currency holding is converted on its own" do
    investment = long_term_investment
    create_balance(account: investment, date: Date.new(2025, 6, 1), balance: 10_000, cash_balance: 4_000)
    holding!(investment, Date.new(2025, 6, 1), amount: 5_000, currency: "EUR")
    store_rate!("EUR", "USD", Date.new(2025, 6, 1), 1.2)

    assert_equal usd(4_000), ledger.account_values(investment, Date.new(2025, 6, 1)).cash
  end

  test "long-term shares: a holding with no rate is a gap, never converted 1:1" do
    investment = long_term_investment
    create_balance(account: investment, date: Date.new(2025, 6, 1), balance: 10_000, cash_balance: 4_000)
    holding!(investment, Date.new(2025, 6, 1), amount: 5_000, currency: "EUR")

    values = ledger.account_values(investment, Date.new(2025, 6, 1))
    assert_nil values.cash
    assert_equal %i[missing_fx_rate], values.gaps.map(&:reason)
  end

  test "long-term shares with no holdings use the stored cash balance" do
    investment = long_term_investment
    create_balance(account: investment, date: Date.new(2025, 6, 1), balance: 10_000, cash_balance: 2_500)

    assert_equal usd(2_500), ledger.account_values(investment, Date.new(2025, 6, 1)).cash
  end

  private
    def ledger = Zakah::Ledger.new(@user, today: TODAY, window_days: 365)

    def eur_account = foreign_account("EUR")

    def foreign_account(currency)
      account = @user.family.accounts.create!(name: "#{currency} savings", balance: 100, currency: currency,
                                              accountable: Depository.new, owner: @user)
      include_account!(@user, account)
      account
    end

    def long_term_investment
      accounts(:investment).tap { |account| include_account!(@user, account, asset_kind: "long_term_fixed") }
    end

    def holding!(account, date, amount:, currency:)
      Holding.create!(account: account, security: securities(:msft), date: date, qty: 1, price: amount,
                      amount: amount, currency: currency)
    end
end
