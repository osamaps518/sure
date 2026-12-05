require_relative "balance_test_helper"

module ZakahWalkTestHelper
  include BalanceTestHelper

  HAWL_START_ON = Date.new(2025, 6, 26)
  HAWL_ANNIVERSARY_ON = Date.new(2026, 6, 16)
  HAWL_TODAY = Date.new(2026, 6, 17)

  def seed_checking_balances(user, balances)
    account = accounts(:depository)
    account.balances.delete_all
    ZakahAccountSetting.create!(user: user, account: account, included: true)
    balances.each { |date, balance| create_balance(account: account, date: date, balance: balance) }
    account
  end

  def seed_metal_quotes(from, to = from, step: 6, metals: { "XAU" => 100, "XAG" => 1 })
    quotes = from.step(to, step).flat_map do |date|
      metals.map do |code, per_gram|
        { from_currency: code, to_currency: "USD", date: date, rate: Zakah::MetalPrice::TROY_OUNCE_GRAMS * per_gram }
      end
    end
    ExchangeRate.insert_all!(quotes)
  end

  def seed_anniversary_example(user, through: HAWL_TODAY)
    account = seed_checking_balances(user, HAWL_START_ON - 1 => 400, HAWL_START_ON => 10_000,
                                         HAWL_ANNIVERSARY_ON => 20_000, HAWL_TODAY => 30_000)
    seed_metal_quotes(HAWL_TODAY - 1.year, through)
    account
  end

  def travel_to_family_day(user, day)
    travel_to user.family.resolved_time_zone.local(day.year, day.month, day.day, 12)
  end
end
