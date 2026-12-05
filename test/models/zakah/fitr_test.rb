require "test_helper"

class Zakah::FitrTest < ActiveSupport::TestCase
  setup do
    @today = Date.new(2026, 12, 5)
    @rules = Zakah::Madhab.for("maliki")
  end

  test "3 kg per person, and A$20 per person converted with the stored rate" do
    ExchangeRate.where(from_currency: "AUD", to_currency: "USD").delete_all
    ExchangeRate.create!(from_currency: "AUD", to_currency: "USD", date: @today - 1, rate: 0.5)

    fitr = fitr(people: "4")
    assert_equal 12, fitr.total_kg
    assert_equal Money.new(40, "USD"), fitr.cash_value
  end

  test "no stored rate gives no cash value" do
    ExchangeRate.where(from_currency: "AUD", to_currency: "EUR").delete_all

    assert_nil fitr(people: "4", currency: "EUR").cash_value
  end

  test "the user's price per kg replaces the default" do
    fitr = fitr(people: "2", price_per_kg: "1.5")

    assert fitr.custom_price?
    assert_not fitr.cash_allowed?, "Maliki gives the food itself"
    assert_equal Money.new(9, "USD"), fitr.cash_value
  end

  test "Eid is the next 1 Shawwal" do
    fitr = fitr(people: nil)

    assert_equal 1, fitr.people
    assert_equal Date.new(2027, 3, 9), fitr.eid_on
    assert_equal Zakah::HijriDate.new(year: 1448, month: 10, day: 1), fitr.eid_hijri
  end

  private
    def fitr(people:, currency: "USD", price_per_kg: nil)
      Zakah::Fitr.for(people: people, price_per_kg: price_per_kg, currency: currency, rules: @rules, today: @today)
    end
end
