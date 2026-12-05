# A charity estimate, not a fiqh rule: how many families a zakah amount could
# feed for a month, priced at Islamic Relief Australia's food pack. The pack is
# converted into the zakah's currency with stored rates only, on the valuation
# day, so the page never calls a provider. The estimate line in
# config/locales/views/zakah/en.yml quotes the same price and family size.
class Zakah::FamilyFood
  COST_AMOUNT = 99
  COST_CURRENCY = "AUD"
  FAMILY_SIZE = 5
  DAYS_PER_MONTH = 30
  SOURCE = Zakah::Source.new(
    label: "Islamic Relief Australia: Ramadan food packs",
    url: "https://islamicrelief.org.au/our-work/islamic-giving/ramadan-food-packs/"
  )

  attr_reader :due, :on

  # nil when no stored rate covers the day, or the amount feeds no one for a day.
  def self.for(due, on:)
    rates = Zakah::Rates.load({ [ COST_CURRENCY, due.currency.iso_code ] => [ on..on ] })
    estimate = new(due, on: on, rates: rates)
    estimate if estimate.days&.positive?
  end

  def initialize(due, on:, rates:)
    @due = due
    @on = on
    @rates = rates
  end

  # The pack's cost in the zakah's currency; nil without a stored rate.
  def cost
    return @cost if defined?(@cost)

    @cost = begin
      @rates.exchange(Money.new(COST_AMOUNT, COST_CURRENCY), to: due.currency.iso_code, date: on)
    rescue Money::ConversionError
      nil
    end
  end

  # Rounded down so the estimate never overstates.
  def families = cost && (due.amount / cost.amount).floor

  def days = cost && (due.amount * DAYS_PER_MONTH / cost.amount).floor
end
