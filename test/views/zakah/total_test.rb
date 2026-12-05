require "test_helper"

class Zakah::TotalViewTest < ActionView::TestCase
  helper ZakahHelper

  setup do
    @rules = Zakah::Madhab.for("maliki")
  end

  test "lists what the total adds up, by ruling in the madhab's order, then the total" do
    render_total(
      [
        line(accounts(:property), 3_000, :for_resale, :market_value),
        line(accounts(:depository), 1_000, :depository, :full_balance),
        line(accounts(:investment), 2_000, :trading, :market_value),
        line(accounts(:connected), 500, :depository, :full_balance),
        line(accounts(:vehicle), 20_000, :vehicle, :exempt),
        line(accounts(:crypto), 700, :crypto, :review)
      ],
      total: usd(6_500)
    )

    assert_equal %w[depository trading for_resale], css_select("[data-zakah-total-section]").map { |section| section["data-zakah-total-section"] }
    assert_select "[data-zakah-total-section=depository]" do
      assert_select "h3", text: I18n.t("zakah.total.sections.depository")
      assert_select "tbody th", count: 2
      assert_select "dt", text: I18n.t("zakah.total.subtotal")
      assert_select "dd.privacy-sensitive", text: "$1,500.00"
    end
    assert_select "[data-zakah-total-section=trading]" do
      assert_select "h3", text: I18n.t("zakah.asset_kinds.trading")
      assert_select "tbody td.privacy-sensitive", text: "$2,000.00"
      assert_select "dl", count: 0
    end
    assert_select "[data-zakah-total-section=for_resale] h3", text: I18n.t("zakah.asset_kinds.for_resale")
    assert_select "tbody th", text: /#{accounts(:vehicle).name}|#{accounts(:crypto).name}/, count: 0
    assert_select "[data-zakah-total-section] + dl dd.privacy-sensitive", text: "$6,500.00"
  end

  test "a value that isn't known leaves its subtotal and the total unknown" do
    render_total(
      [ line(accounts(:depository), 1_000, :depository, :full_balance), line(accounts(:connected), nil, :depository, :full_balance) ],
      total: nil
    )

    assert_select "[data-zakah-total-section=depository] dd", text: I18n.t("zakah.unknown_amount")
    assert_select "[data-zakah-total-section] + dl dd", text: I18n.t("zakah.unknown_amount")
  end

  test "with nothing counted only the total shows" do
    render_total([ line(accounts(:vehicle), 20_000, :vehicle, :exempt) ], total: usd(0))

    assert_select "[data-zakah-total-section]", count: 0
    assert_select "dt", text: I18n.t("zakah.total.amount")
    assert_select "dd.privacy-sensitive", text: "$0.00"
  end

  private
    def usd(amount) = Money.new(amount, "USD")

    def line(account, amount, ruling_key, treatment)
      Zakah::NetWealth::Line.new(account: account, value: amount && usd(amount), ruling_key: ruling_key, treatment: treatment,
                               debt_offset: nil, history_starts_on: nil, gaps: [])
    end

    def render_total(lines, total:)
      breakdown = Zakah::NetWealth::Breakdown.new(lines: lines, zakatable_total: total, eligible_debt: usd(0), surplus_assets: usd(0),
                                                 earned_interest: nil, interest_owed: nil, gaps: [])
      render partial: "zakah/total",
             locals: { breakdown: breakdown, rules: @rules, gap_groups: { total: { owned: [], blocking: [], inherited: [] } } }
    end
end
