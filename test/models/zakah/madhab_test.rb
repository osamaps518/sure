require "test_helper"

class Zakah::MadhabTest < ActiveSupport::TestCase
  test "for builds every registered madhab" do
    assert_equal %w[islamweb hanafi maliki shafii hanbali], Zakah::Madhab.keys
    Zakah::Madhab.keys.each do |key|
      profile = Zakah::Madhab.for(key)

      assert_kind_of Zakah::Madhabs::Islamweb, profile
      assert_equal key, profile.key
    end
  end

  test "for raises on an unknown key" do
    assert_raises(KeyError) { Zakah::Madhab.for("unknown") }
    assert_raises(KeyError) { Zakah::Madhab.for(Zakah::Madhab::CUSTOM) }
  end
end
