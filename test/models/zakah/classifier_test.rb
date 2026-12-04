require "test_helper"

class Zakah::ClassifierTest < ActiveSupport::TestCase
  include ZakahTestHelper

  test "a depository counts in full" do
    breakdown = classify(account_input("Depository", total: 5_000))

    assert_equal usd(5_000), breakdown.zakatable_total
    assert_equal [ [ :zakatable, :depository ] ], breakdown.lines.map { |line| [ line.role, line.ruling_key ] }
    assert_empty breakdown.gaps
  end

  test "trading shares count their market value, cash included, once" do
    breakdown = classify(account_input("Investment", total: 10_000, cash: 4_000, asset_kind: "trading"))

    assert_equal usd(10_000), breakdown.zakatable_total
  end

  test "long-term shares count their cash only; the holdings are non-zakatable value" do
    breakdown = classify(account_input("Investment", total: 10_000, cash: 4_000, asset_kind: "long_term_fixed",
                                       debt_offset: "surplus"))

    assert_equal usd(4_000), breakdown.zakatable_total
    assert_equal usd(6_000), breakdown.lines.first.exempt_value
    assert_equal usd(6_000), breakdown.surplus_assets
  end

  test "long-term shares with an unknown cash part are incomplete, never counted in full" do
    fx_gap = Zakah::Gap.new(reason: :missing_fx_rate, subject: "EUR")
    breakdown = classify(account_input("Investment", total: 10_000, cash: nil, asset_kind: "long_term_fixed", gaps: [ fx_gap ]))

    assert_nil breakdown.zakatable_total
    assert_equal [ fx_gap ], breakdown.gaps
  end

  test "a mutual fund counts its market value" do
    assert_equal usd(3_000), classify(account_input("Investment", total: 3_000, asset_kind: "mutual_fund")).zakatable_total
  end

  test "an untagged investment is listed for review and makes the estimate incomplete" do
    breakdown = classify(account_input("Investment", total: 3_000, name: "brokerage"))

    assert_equal [ Zakah::Gap.new(reason: :asset_kind_missing, subject: "brokerage") ], breakdown.gaps
    assert_equal :review, breakdown.lines.first.role
    assert_nil breakdown.lines.first.value
    assert_nil breakdown.zakatable_total
  end

  test "an investment marked mixed or not sure is incomplete" do
    breakdown = classify(account_input("Investment", total: 3_000, asset_kind: "unknown", name: "401k"))

    assert_equal [ Zakah::Gap.new(reason: :asset_kind_unknown, subject: "401k") ], breakdown.gaps
  end

  test "property for resale counts; property not for resale, including the home, does not" do
    breakdown = classify(account_input("Property", total: 200_000, asset_kind: "for_resale", name: "land"),
                         account_input("Property", total: 500_000, asset_kind: "not_for_resale", name: "home"))

    assert_equal usd(200_000), breakdown.zakatable_total
    assert_equal usd(500_000), breakdown.lines.last.exempt_value
    assert_empty breakdown.gaps, "with no debt, the home needs no offset tag"
  end

  test "an untagged property is incomplete" do
    assert_equal %i[asset_kind_missing], classify(account_input("Property", total: 1)).gaps.map(&:reason)
  end

  test "a vehicle and worn jewelry are exempt" do
    breakdown = classify(account_input("Vehicle", total: 20_000),
                         account_input("OtherAsset", total: 3_000, asset_kind: "worn_jewelry"))

    assert_equal usd(0), breakdown.zakatable_total
    assert_equal %i[exempt exempt], breakdown.lines.map(&:role)
    assert_empty breakdown.gaps
  end

  test "crypto and other assets need review: listed, with no amount" do
    breakdown = classify(account_input("Crypto", total: 1_000, name: "wallet"),
                         account_input("OtherAsset", total: 500, asset_kind: "other", name: "art"))

    assert_equal [ Zakah::Gap.new(reason: :needs_review, subject: "wallet"), Zakah::Gap.new(reason: :needs_review, subject: "art") ],
                 breakdown.gaps
    assert_equal %i[crypto other_asset], breakdown.lines.map(&:ruling_key)
    assert breakdown.lines.all? { |line| line.role == :review && line.value.nil? }
    assert_nil breakdown.zakatable_total
  end

  test "savings gold held as an account balance asks for its weight" do
    breakdown = classify(account_input("OtherAsset", total: 9_000, asset_kind: "savings_gold"))

    assert_equal %i[metal_weight_missing], breakdown.gaps.map(&:reason)
  end

  test "an untagged other asset is incomplete" do
    assert_equal %i[asset_kind_missing], classify(account_input("OtherAsset", total: 1)).gaps.map(&:reason)
  end

  test "a missing rate for one account makes the total unknown, not smaller" do
    fx_gap = Zakah::Gap.new(reason: :missing_fx_rate, subject: "EUR")
    breakdown = classify(account_input("Depository", total: 5_000),
                         account_input("Depository", total: nil, interest: nil, gaps: [ fx_gap ]))

    assert_nil breakdown.zakatable_total
    assert_nil breakdown.earned_interest
    assert_equal [ fx_gap ], breakdown.gaps
  end

  test "an overdrawn account counts as debt" do
    breakdown = classify(account_input("Depository", total: 5_000), account_input("Depository", total: -300, name: "overdrawn"))

    assert_equal usd(5_000), breakdown.zakatable_total
    assert_equal usd(300), breakdown.eligible_debt
  end

  test "earned interest is taken out of the total and reported apart" do
    breakdown = classify(account_input("Depository", total: 5_000, interest: 120),
                         account_input("Investment", total: 2_000, asset_kind: "trading", interest: 30))

    assert_equal usd(6_850), breakdown.zakatable_total
    assert_equal usd(150), breakdown.earned_interest
  end

  test "interest in an exempt or unreviewed asset is still given away" do
    breakdown = classify(account_input("Property", total: 100_000, asset_kind: "not_for_resale", interest: 40),
                         account_input("Crypto", total: 1_000, interest: 10))

    assert_equal usd(50), breakdown.earned_interest
  end

  test "interest above the balance is a gap" do
    breakdown = classify(account_input("Depository", total: 100, interest: 150))

    assert_equal %i[interest_exceeds_value], breakdown.gaps.map(&:reason)
    assert_nil breakdown.zakatable_total
  end

  test "due and deferred debts count in full, less the interest owed" do
    breakdown = classify(account_input("Loan", total: 12_000, interest: 2_000),
                         account_input("CreditCard", total: 1_000),
                         account_input("OtherLiability", total: 500))

    assert_equal usd(11_500), breakdown.eligible_debt
    assert_equal usd(2_000), breakdown.interest_owed
    assert_equal usd(0), breakdown.earned_interest, "interest owed is not earned interest"
  end

  test "a liability in credit lowers the debt without a gap" do
    breakdown = classify(account_input("CreditCard", total: -50), account_input("Loan", total: 1_000))

    assert_equal usd(950), breakdown.eligible_debt
    assert_empty breakdown.gaps
  end

  test "debt is set against surplus, never against personal need" do
    breakdown = classify(account_input("Depository", total: 30_000),
                         account_input("Loan", total: 15_000),
                         account_input("Property", total: 10_000, asset_kind: "not_for_resale", debt_offset: "surplus", name: "land"),
                         account_input("Vehicle", total: 25_000, debt_offset: "personal_need"))

    assert_equal usd(15_000), breakdown.eligible_debt
    assert_equal usd(10_000), breakdown.surplus_assets
    assert_empty breakdown.gaps
  end

  test "an untagged non-zakatable asset is a gap only when there is debt" do
    no_debt = classify(account_input("Vehicle", total: 25_000))
    with_debt = classify(account_input("Vehicle", total: 25_000, name: "car"), account_input("Loan", total: 1))

    assert_empty no_debt.gaps
    assert_equal [ Zakah::Gap.new(reason: :debt_offset_missing, subject: "car") ], with_debt.gaps
  end

  test "long-term shares' holdings need an offset tag when there is debt" do
    breakdown = classify(account_input("Investment", total: 10_000, cash: 4_000, asset_kind: "long_term_fixed", name: "shares"),
                         account_input("Loan", total: 1))

    assert_equal [ Zakah::Gap.new(reason: :debt_offset_missing, subject: "shares") ], breakdown.gaps
  end

  test "zakatable and unvalued assets are never surplus" do
    breakdown = classify(account_input("Depository", total: 30_000, debt_offset: "surplus"),
                         account_input("Crypto", total: 5_000, debt_offset: "surplus"),
                         account_input("Loan", total: 1_000))

    assert_equal usd(0), breakdown.surplus_assets
  end
end
