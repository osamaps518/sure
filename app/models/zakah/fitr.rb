# Zakat al-Fitr for the people a user pays for: one sa' of staple food each,
# due before the Eid prayer. The cash value is a charity figure, not a fiqh
# rule: Islamic Relief Australia's A$20 per person, converted with stored
# rates only (like Zakah::FamilyFood), so the page never calls a provider.
# The user may give their own food price per kg instead.
class Zakah::Fitr
  SA_KG = 3
  PER_PERSON_AMOUNT = 20
  PER_PERSON_CURRENCY = "AUD"
  MAX_PEOPLE = 50
  SOURCE = Zakah::Source.new(
    label: "Islamic Relief Australia: Zakat al-Fitr 2026",
    url: "https://islamicrelief.org.au/zakat-al-fitr-in-australia-what-it-is-how-much-to-pay-and-when-to-give/"
  )
  # Who it is paid for: oneself and those one supports.
  WHO_SOURCE = Zakah::Source.new(label: "en/84612", url: "https://www.islamweb.net/en/fatwa/84612/")
  EID_MONTH = 10

  attr_reader :people, :price_per_kg, :currency, :rules, :today

  def self.for(people:, currency:, rules:, today:, price_per_kg: nil)
    rates = Zakah::Rates.load({ [ PER_PERSON_CURRENCY, currency ] => [ today..today ] })
    new(people: people, currency: currency, rules: rules, today: today, rates: rates, price_per_kg: price_per_kg)
  end

  def initialize(people:, currency:, rules:, today:, rates:, price_per_kg: nil)
    @people = parse_people(people)
    @price_per_kg = parse_price(price_per_kg)
    @currency = currency
    @rules = rules
    @today = today
    @rates = rates
  end

  def total_kg = people * SA_KG

  def custom_price? = price_per_kg.present?

  # In the family currency: the user's price per kg, or A$20 per person
  # converted on today's date; nil without a stored rate.
  def cash_value
    return Money.new(total_kg * price_per_kg, currency) if custom_price?

    @rates.exchange(Money.new(people * PER_PERSON_AMOUNT, PER_PERSON_CURRENCY), to: currency, date: today)
  rescue Money::ConversionError
    nil
  end

  def payment = rules.fitr_payment

  # Only Hanafi allows paying the cash value; the page hides it otherwise.
  def cash_allowed? = payment.value == :cash_allowed

  # The next 1 Shawwal on or after today; nil outside the calendar table.
  def eid_on
    return @eid_on if defined?(@eid_on)

    @eid_on = begin
      hijri = calendar.from_date(today)
      eid = hijri && calendar.to_date(Zakah::HijriDate.new(year: hijri.year, month: EID_MONTH, day: 1))
      eid = calendar.to_date(Zakah::HijriDate.new(year: hijri.year + 1, month: EID_MONTH, day: 1)) if eid && eid < today
      eid
    end
  end

  def eid_hijri = eid_on && calendar.from_date(eid_on)

  private
    def calendar = @calendar ||= Zakah::Calendar.for(:umm_al_qura)

    def parse_people(value)
      Integer(value.presence || 1, exception: false)&.clamp(1, MAX_PEOPLE) || 1
    end

    # A positive decimal, or nil to use the A$20 default.
    def parse_price(value)
      price = BigDecimal(value.to_s, exception: false) if value.present?
      price if price&.positive?
    end
end
