require "test_helper"

class ZakahHelperTest < ActionView::TestCase
  include ApplicationHelper

  test "an unknown figure reads Unknown, never 0" do
    assert_equal I18n.t("zakah.unknown_amount"), zakah_money(nil)
    assert_equal format_money(Money.new(0, "USD")), zakah_money(Money.new(0, "USD"))
  end

  test "a gap names its account and date" do
    gap = Zakah::Gap.new(reason: :missing_fx_rate, subject: "EUR", on: Date.new(2025, 6, 1))
    assert_equal "There's no EUR exchange rate for June 01, 2025.", zakah_gap_message(gap)

    gap = Zakah::Gap.new(reason: :asset_kind_missing, subject: accounts(:investment))
    assert_equal "Choose what #{accounts(:investment).name} is held for.", zakah_gap_message(gap)
  end

  test "every gap the engine reports has a message" do
    reasons = %i[asset_kind_missing asset_kind_unknown debt_offset_missing interest_exceeds_value
                 metal_weight_missing missing_amount missing_fx_rate needs_review not_built]

    reasons.each { |reason| assert I18n.exists?("zakah.gaps.#{reason}"), "zakah.gaps.#{reason} is missing" }
  end

  test "every asset ruling has a name, and every asset kind a label" do
    Zakah::Madhabs::Islamweb.new.assets.each_key do |key|
      assert I18n.exists?("zakah.rulings.#{key}"), "zakah.rulings.#{key} is missing"
    end
    ZakahAccountSetting::ASSET_KINDS.values.flatten.each do |kind|
      assert I18n.exists?("zakah.asset_kinds.#{kind}"), "zakah.asset_kinds.#{kind} is missing"
    end
  end

  test "a line's note says how it counts" do
    counted = Zakah::NetWealth::Line.new(account: nil, role: :zakatable, ruling_key: :long_term_fixed, value: nil,
                                         exempt_value: nil, interest: nil, debt_offset: nil, gaps: [])

    assert_equal "Counted · cash only", zakah_line_note(counted)
    assert_equal "Needs review", zakah_line_note(counted.with(role: :review, ruling_key: nil))
  end
end
