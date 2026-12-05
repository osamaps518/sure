require "test_helper"

class Zakah::FamilyFoodTest < ActiveSupport::TestCase
  setup do
    @on = Date.new(2026, 3, 14)
  end

  test "rounds families down" do
    assert_equal 3, food(Money.new(297, "AUD")).families
    assert_equal 2, food(Money.new(BigDecimal("296.99"), "AUD")).families
  end

  test "less than one family counts days, and nothing when not even a day" do
    small = food(Money.new(66, "AUD"))
    assert_equal 0, small.families
    assert_equal 20, small.days
    assert_nil Zakah::FamilyFood.for(Money.new(2, "AUD"), on: @on)
  end

  test "converts the pack with the stored rate on or before the valuation day" do
    ExchangeRate.create!(from_currency: "AUD", to_currency: "USD", date: @on - 1, rate: 0.5)
    ExchangeRate.create!(from_currency: "AUD", to_currency: "USD", date: @on + 1, rate: 2)

    usd = Zakah::FamilyFood.for(Money.new(100, "USD"), on: @on)
    assert_equal Money.new(BigDecimal("49.5"), "USD"), usd.cost
    assert_equal 2, usd.families
  end

  test "no stored rate shows nothing" do
    ExchangeRate.where(from_currency: "AUD", to_currency: "EUR").delete_all

    assert_nil Zakah::FamilyFood.for(Money.new(10_000, "EUR"), on: @on)
  end

  private
    def food(due) = Zakah::FamilyFood.for(due, on: @on)
end
