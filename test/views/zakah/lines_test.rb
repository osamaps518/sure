require "test_helper"

class Zakah::LinesViewTest < ActionView::TestCase
  helper ZakahHelper

  setup do
    Current.stubs(:family).returns(families(:dylan_family))
    families(:dylan_family).stubs(:date_format).returns("%d.%m.%Y")
  end

  test "puts the ruling and history under the account name, in two columns" do
    checking = accounts(:depository)
    render_lines(line(checking, treatment: :full_balance, history_starts_on: Date.new(2025, 6, 25)))

    assert_select "thead th", count: 2
    assert_select "tbody th", text: /#{checking.name}/ do
      assert_select "span", text: "History from 25.06.2025"
      assert_select "[data-zakah-line-ruling] span[title]", text: I18n.t("zakah.treatments.full_balance")
    end
    assert_select "tbody td.privacy-sensitive", text: "$1,000.00"
  end

  test "a line needing review shows one pill carrying its gaps" do
    crypto = accounts(:crypto)
    gap = Zakah::Gap.new(reason: :needs_review, subject: crypto)
    render_lines(line(crypto, treatment: :review, gaps: [ gap ]))

    message = I18n.t("zakah.gaps.needs_review", account: crypto.name)
    assert_select "[data-zakah-line-ruling] > span", count: 1
    assert_select "[data-zakah-line-ruling] > span[title=?]", message, text: I18n.t("zakah.treatments.review")
  end

  test "a line with another ruling keeps a separate review pill for its gaps" do
    investment = accounts(:investment)
    gap = Zakah::Gap.new(reason: :no_balance_history, subject: investment)
    render_lines(line(investment, treatment: :market_value, gaps: [ gap ]))

    assert_select "[data-zakah-line-ruling] > span", count: 2
    assert_select "[data-zakah-line-ruling] > span[title=?]", I18n.t("zakah.gaps.no_balance_history", account: investment.name),
                  text: I18n.t("zakah.lines.warning")
  end

  private
    def line(account, treatment:, gaps: [], history_starts_on: nil)
      Zakah::NetWealth::Line.new(account: account, value: Money.new(1000, "USD"), ruling_key: nil, treatment: treatment,
                               debt_offset: nil, history_starts_on: history_starts_on, gaps: gaps)
    end

    def render_lines(*lines)
      render partial: "zakah/lines", locals: { lines: lines, label: "Assets" }
    end
end
