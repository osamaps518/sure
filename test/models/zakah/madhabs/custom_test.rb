require "test_helper"

class Zakah::Madhabs::CustomTest < ActiveSupport::TestCase
  test "each choice takes the value and sources of a madhab holding it; the rest follows the default, Maliki" do
    custom = Zakah::Madhabs::Custom.new("worn_jewelry" => "counted", "debt_method" => "none")
    hanafi = Zakah::Madhabs::Hanafi.new
    shafii = Zakah::Madhabs::Shafii.new
    maliki = Zakah::Madhabs::Maliki.new

    assert_equal hanafi.worn_jewelry, custom.assets.fetch(:worn_jewelry)
    assert_equal shafii.debt_method, custom.debt_method
    assert_equal :none, custom.debts.value.fetch(:method)
    assert_equal maliki.hawl_break, custom.hawl_break
    assert_equal maliki.hawl, custom.hawl
    assert_equal maliki.rate, custom.rate
    assert_equal %w[hanafi], custom.holders(:worn_jewelry)
    assert_nil custom.holders(:hawl_break)
  end

  test "Start from fills in a madhab's views" do
    assert_equal({ "worn_jewelry" => "counted", "debt_method" => "full", "hawl_break" => "at_ends", "fitr_payment" => "cash_allowed" },
                 Zakah::Madhabs::Custom.choices_of("hanafi"))
    assert_equal({ "worn_jewelry" => "exempt", "debt_method" => "surplus_first", "hawl_break" => "any_day", "fitr_payment" => "food_only" },
                 Zakah::Madhabs::Custom.choices_of("maliki"))
  end

  test "a setting following its own rules builds them, and an unknown option makes it invalid" do
    setting = ZakahSetting.new(user: users(:family_admin), madhab: "custom", custom_rules: { "hawl_break" => "at_ends" })

    assert setting.valid?
    assert_equal :at_ends, setting.rules.hawl.value.fetch(:break_below_nisab)

    setting.custom_rules = { "hawl_break" => "never" }
    assert_not setting.valid?
    assert setting.errors.of_kind?(:custom_rules, :invalid)

    setting.custom_rules = { "rate" => "any_day" }
    assert_not setting.valid?
  end
end
