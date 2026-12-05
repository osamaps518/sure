require "test_helper"

class Zakah::MadhabTest < ActiveSupport::TestCase
  test "for builds every registered madhab" do
    assert_equal %w[hanafi maliki shafii hanbali], Zakah::Madhab.keys
    Zakah::Madhab.keys.each do |key|
      profile = Zakah::Madhab.for(key)

      assert_kind_of Zakah::Madhabs::Base, profile
      assert_equal key, profile.key
    end
  end

  test "for raises on an unknown key" do
    assert_raises(KeyError) { Zakah::Madhab.for("unknown") }
    assert_raises(KeyError) { Zakah::Madhab.for("islamweb") }
    assert_raises(KeyError) { Zakah::Madhab.for(Zakah::Madhab::CUSTOM) }
  end
end
