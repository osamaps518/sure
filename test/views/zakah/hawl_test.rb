require "test_helper"
require_relative "../../support/zakah_walk_test_helper"

class Zakah::HawlViewTest < ActionView::TestCase
  include ZakahWalkTestHelper
  include ZakahHelper

  helper ZakahHelper

  setup do
    @user = users(:family_admin)
    travel_to_family_day(@user, HAWL_TODAY)
    @rules = Zakah::Madhabs::Islamweb.new
    Current.stubs(:family).returns(families(:dylan_family))
    families(:dylan_family).stubs(:date_format).returns("%d.%m.%Y")
  end

  test "explains the term and shows the real gaps when there is no start date" do
    html = render_hawl(status)

    assert_includes html, I18n.t("zakah.hawl.explanation")
    assert_includes html, I18n.t("zakah.hawl.no_start_on")
    assert_select_in html, "[data-zakah-hawl=anniversary]", count: 0
    assert_select_in html, "details#zakah-step-hawl[open] [data-zakah-gaps] li p",
                     text: "Your wealth could not be compared with nisab on 17.06.2026."
    assert_select_in html, "[data-zakah-gaps] a.text-link.underline[href='#{edit_zakah_hawl_path}'][data-turbo-frame=modal]",
                     text: I18n.t("zakah.hawl.open_form")
    assert_select_in html, "[data-zakah-gaps] a.bg-inverse", count: 0
    assert_select_in html, "form[action='#{zakah_hawl_path}']", count: 0
  end

  test "proposes the found date, previews a past anniversary and offers a PATCH confirmation" do
    seed_anniversary_example(@user)

    html = render_hawl(status)

    assert_select_in html, "[data-zakah-hawl=found] dd", text: "26.06.2025"
    assert_select_in html, "[data-zakah-hawl=anniversary]",
                     text: "With this start date, your hawl anniversary is 16.06.2026 (1 Muharram 1448 AH)."
    assert_select_in html, "#zakah-step-hawl > summary", text: /1 to review/
    assert_select_in html, "[data-zakah-gaps] li p", text: I18n.t("zakah.gaps.hawl_start_unconfirmed")
    assert_select_in html, "[data-zakah-gaps] a", count: 0
    assert_select_in html, "div.flex > form[action='#{zakah_hawl_path}'][method=post] button#zakah-hawl-confirm", text: "Confirm this date"
    assert_select_in html, "div.flex > a[href='#{edit_zakah_hawl_path}'][data-turbo-frame=modal]", text: "Use a different date"
    assert_select_in html, "form[action='#{zakah_hawl_path}'] input[name='_method'][value='patch']"
    assert_select_in html, "form[action='#{zakah_hawl_path}'] input[name='zakah_setting[hawl_start_on]'][value='2025-06-26']"
    assert_select_in html, "a[href='#{edit_zakah_hawl_path}'][data-turbo-frame=modal]"
  end

  test "a history gap shows the known lower bound and dates the blocking comparison" do
    seed_checking_balances(@user, HAWL_TODAY - 10 => 400, HAWL_TODAY - 9 => 1000)
    seed_metal_quotes(HAWL_TODAY - 10, HAWL_TODAY, step: 1, metals: { "XAU" => 100 })
    [ HAWL_TODAY - 9, HAWL_TODAY - 2 ].each { |date| seed_metal_quotes(date, metals: { "XAG" => 1 }) }

    html = render_hawl(status)

    assert_select_in html, "[data-zakah-hawl=since_at_least]", text: "Above nisab since at least 15.06.2026."
    assert_select_in html, "[data-zakah-gaps] li p", text: "Your wealth could not be compared with nisab on 14.06.2026."
    assert_select_in html, "[data-zakah-gaps] li p", text: "Silver price unavailable for this date.", count: 0
    assert_select_in html, "[data-zakah-hawl=found], [data-zakah-hawl=anniversary]", count: 0
    assert_select_in html, "form[action='#{zakah_hawl_path}']", count: 0
  end

  test "shows the found date alongside the confirmed date and their anniversary in the family's date format" do
    seed_anniversary_example(@user)
    confirm(HAWL_START_ON)

    html = render_hawl(status(HAWL_ANNIVERSARY_ON - 1))

    assert_select_in html, "[data-zakah-hawl=found] dd", text: "26.06.2025"
    assert_select_in html, "[data-zakah-hawl=start] dd", text: "26.06.2025 (1 Muharram 1447 AH)"
    assert_select_in html, "[data-zakah-hawl=anniversary]", text: "Hawl completes on 16.06.2026 (1 Muharram 1448 AH)."
    assert_select_in html, "form[action='#{zakah_hawl_path}']", count: 0
    assert_select_in html, "a[href='#{edit_zakah_hawl_path}'][data-turbo-frame=modal]", text: I18n.t("zakah.hawl.open_form")
    assert_select_in html, "details[open], [data-zakah-gaps]", count: 0
  end

  test "says when the hawl is complete" do
    confirm(HAWL_START_ON)

    html = render_hawl(status)

    assert_select_in html, "[data-zakah-hawl=anniversary]", text: "Hawl completed on 16.06.2026 (1 Muharram 1448 AH)."
    assert_select_in html, "form[action='#{zakah_hawl_path}']", count: 0
  end

  test "a date outside the calendar shows without a Hijri date, with the reason" do
    confirm(Date.new(1900, 1, 1))

    html = render_hawl(status)

    assert_select_in html, "[data-zakah-hawl=start] dd", text: "01.01.1900"
    assert_select_in html, "[data-zakah-hawl=anniversary]", count: 0
    assert_includes html, I18n.t("zakah.gaps.outside_calendar_range")
  end

  test "warns about the low that resets a saved start and offers the proven restart" do
    start = HAWL_START_ON
    today = start + 5
    seed_checking_balances(@user, start - 1 => 400, start => 1000, start + 2 => 400, start + 3 => 1200)
    seed_metal_quotes(start - 1, today)
    confirm(start)

    html = render_hawl(status(today))

    assert_select_in html, "[data-zakah-hawl=reset] p.privacy-sensitive",
                     text: "Your start date of 26.06.2025 no longer counts. On 28.06.2025, your net wealth was $400.00, below the nisab of $595.00."
    assert_select_in html, "[data-zakah-hawl=reset] p",
                     text: "A new hawl starts when your wealth reaches nisab again. If this history is wrong, correct the account’s balance history in Sure."
    assert_select_in html, "[data-zakah-hawl=found] dt", text: "Your hawl restarted on"
    assert_select_in html, "[data-zakah-hawl=found] dd", text: "29.06.2025"
    assert_select_in html, "[data-zakah-hawl=start]", count: 0
    assert_select_in html, "form[action='#{zakah_hawl_path}'] button", text: "Confirm this date"
  end

  test "warnings on the start date refer to assets and keep each account's history start in hawl" do
    account = accounts(:depository)
    history = Zakah::Hawl::HistoryCheck.new(
      gaps: [ Zakah::Gap.new(reason: :before_history, subject: account, on: Date.new(2025, 9, 1)),
              Zakah::Gap.new(reason: :missing_fx_rate, subject: account, on: Date.new(2025, 6, 26)) ],
      accounts: [ [ account, Date.new(2025, 9, 1) ] ]
    )

    confirm(HAWL_START_ON)
    html = render_hawl(status, history: history)

    assert_select_in html, "[data-zakah-hawl=history] li", text: "#{account.name}: history starts on 01.09.2025"
    assert_select_in html, "details[open], [data-zakah-gaps]", count: 0
    assert_select_in html, "[data-zakah-inherited-gaps=hawl] a.text-link[href='#zakah-step-assets']", text: "See step 1"
    assert_select_in html, "[data-zakah-hawl=enter_yourself]", text: I18n.t("zakah.hawl.history.enter_yourself")
  end

  test "no history section when the start date's net wealth has no history gaps" do
    history = Zakah::Hawl::HistoryCheck.new(gaps: [], accounts: [])

    confirm(HAWL_START_ON)
    html = render_hawl(status, history: history)

    assert_select_in html, "[data-zakah-hawl=history]", count: 0
    assert_select_in html, "[data-zakah-hawl=enter_yourself]", count: 0
    assert_select_in html, "details[open], [data-zakah-gaps], [data-zakah-inherited-gaps]", count: 0
  end

  private
    def render_hawl(hawl, history: nil)
      breakdown = hawl.valuation_breakdown
      nisab = hawl.valuation_nisab
      net = Zakah::Calculator.net(breakdown, rules: @rules)
      comparison = Zakah::Calculator.compare(net: net.net, nisab: nisab)
      result = Zakah::Calculator.result(hawl: hawl, comparison: comparison, net: net.net, rules: @rules)
      gap_groups = zakah_gap_groups(breakdown: breakdown, net: net, nisab: nisab, comparison: comparison, hawl: hawl,
                                    history: history, result: result, preparing_prices: false)
      render(partial: "zakah/hawl", locals: { hawl: hawl, history: history, gap_groups: gap_groups })
    end

    def confirm(date)
      assert @user.create_zakah_setting!.confirm_hawl_start(date)
    end

    def status(today = HAWL_TODAY) = Zakah::Hawl.new(@user).status(today)

    def assert_select_in(html, selector, **options)
      assert_select Nokogiri::HTML::DocumentFragment.parse(html), selector, **options
    end
end
