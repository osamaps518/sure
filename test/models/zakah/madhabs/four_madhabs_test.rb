require "test_helper"

class Zakah::Madhabs::FourMadhabsTest < ActiveSupport::TestCase
  RULES = {
    "hanafi" => { worn_jewelry: :market_value, debts: :full, break_below_nisab: :at_ends },
    "maliki" => { worn_jewelry: :exempt, debts: :surplus_first, break_below_nisab: :any_day },
    "shafii" => { worn_jewelry: :exempt, debts: :none, break_below_nisab: :any_day },
    "hanbali" => { worn_jewelry: :exempt, debts: :full, break_below_nisab: :any_day }
  }.freeze

  test "the schools differ only on jewelry, debts and the hawl break" do
    maliki = Zakah::Madhabs::Maliki.new

    RULES.each do |key, expected|
      profile = Zakah::Madhab.for(key)

      assert_equal expected[:worn_jewelry], profile.assets.fetch(:worn_jewelry).value, key
      assert_equal expected[:debts], profile.debts.value.fetch(:method), key
      assert_equal expected[:break_below_nisab], profile.hawl.value.fetch(:break_below_nisab), key
      assert_equal maliki.assets.except(:worn_jewelry).transform_values(&:value),
                   profile.assets.except(:worn_jewelry).transform_values(&:value), key
      assert_equal maliki.debts.value.except(:method), profile.debts.value.except(:method), key
      assert_equal maliki.hawl.value.except(:break_below_nisab), profile.hawl.value.except(:break_below_nisab), key
      assert_equal [ maliki.rate.value, maliki.nisab.value ], [ profile.rate.value, profile.nisab.value ], key
    end
  end

  test "the shared base gives none of the three rules, so each school gives its own" do
    base = Zakah::Madhabs::Base.new

    %i[worn_jewelry debt_method hawl_break].each do |rule|
      assert_raises(NotImplementedError) { base.public_send(rule) }
      RULES.each_key { |key| assert_equal Zakah::Madhab::REGISTRY.fetch(key), Zakah::Madhab.for(key).method(rule).owner.name }
    end
  end

  test "only Hanafi allows paying Zakat al-Fitr in cash" do
    expected = { "hanafi" => :cash_allowed, "maliki" => :food_only, "shafii" => :food_only, "hanbali" => :food_only }

    expected.each { |key, payment| assert_equal payment, Zakah::Madhab.for(key).fitr_payment.value, key }
    assert_equal :food_only, Zakah::Madhabs::Custom.new("worn_jewelry" => "counted").fitr_payment.value
    assert_equal :cash_allowed, Zakah::Madhabs::Custom.new("fitr_payment" => "cash_allowed").fitr_payment.value
  end

  test "every ruling cites at least one source with a URL" do
    RULES.each_key do |key|
      profile = Zakah::Madhab.for(key)
      rulings = [ profile.rate, profile.nisab, profile.combine_for_nisab, profile.earned_interest, profile.debts,
                  profile.hawl, profile.worn_jewelry, profile.debt_method, profile.hawl_break, profile.fitr_payment, *profile.assets.values ]

      rulings.each do |ruling|
        assert ruling.sources.any?, "#{key}: #{ruling.value.inspect} has no source"
        ruling.sources.each { |source| assert_match %r{\Ahttps://}, source.url }
      end
    end
  end
end
