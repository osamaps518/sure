require "test_helper"
require_relative "../../support/zakah_walk_test_helper"

class Zakah::CalculationsControllerTest < ActionDispatch::IntegrationTest
  include ZakahWalkTestHelper

  setup do
    @user = users(:family_admin)
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    @user.family.update!(date_format: "%d.%m.%Y")
    sign_in @user
    ensure_tailwind_build
    # Reads stored rates only, like the page.
    ExchangeRate.expects(:find_or_fetch_rate).never
  end

  test "walks from the accounts to the zakah due, with the fatwa behind each step" do
    travel_to_family_day(@user, HAWL_TODAY)
    seed_anniversary_example(@user)
    @user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)
    ZakahAccountSetting.create!(user: @user, account: accounts(:vehicle), included: true)

    get zakah_calculation_path

    assert_response :success
    assert_select "dialog h2", text: I18n.t("zakah.calculations.show.title")
    assert_equal %w[accounts total debts net nisab hawl rate],
                 css_select("section[data-zakah-calculation]").map { |part| part["data-zakah-calculation"] }

    within_part("accounts") do
      assert_select "[data-zakah-calculation-account] dt", text: accounts(:depository).name
      assert_select "[data-zakah-calculation-account] dd.privacy-sensitive", text: "$20,000.00"
      assert_select "[data-zakah-calculation-account]", text: /#{Regexp.escape(I18n.t("zakah.treatments.full_balance"))}/
      assert_select "a[href=?][target=_blank]", "https://www.islamweb.net/en/fatwa/89755/"
      assert_select "[data-zakah-calculation=not_counted]", text: "Not counted: #{accounts(:vehicle).name}"
    end
    within_part("total") do
      assert_select "dd.privacy-sensitive", text: "$20,000.00"
      assert_select "a[href=?]", "https://www.islamweb.net/en/fatwa/401332/"
    end
    within_part("debts") do
      assert_select "dt", text: I18n.t("zakah.debts.eligible_debt")
      assert_select "dt", text: I18n.t("zakah.debts.surplus_applied")
      assert_select "dt", text: I18n.t("zakah.debts.deducted")
      assert_select "dd.privacy-sensitive", text: "$0.00", count: 3
      assert_select "a[href=?]", "https://www.islamweb.net/ar/fatwa/137557/"
    end
    within_part("net") do
      assert_select "dd.privacy-sensitive", text: "$20,000.00"
    end
    within_part("nisab") do
      assert_select "[data-zakah-calculation-metal=gold] dd", text: "85 g × $100.00 per gram (price of 12.06.2026) = $8,500.00"
      assert_select "[data-zakah-calculation-metal=silver] dd", text: "595 g × $1.00 per gram (price of 12.06.2026) = $595.00"
      assert_select "p", text: I18n.t("zakah.nisab.threshold.lower", amount: "$595.00", metal: "silver")
      assert_select "a[href=?]", "https://www.islamweb.net/en/fatwa/470932/"
    end
    within_part("hawl") do
      assert_select "dd", text: "26.06.2025 (1 Muharram 1447 AH)"
      assert_select "dd", text: "16.06.2026 (1 Muharram 1448 AH)"
      assert_select "a[href=?]", "https://www.islamweb.net/en/fatwa/49483/"
    end
    within_part("rate") do
      assert_select "dt", text: "$20,000.00 × 2.5%"
      assert_select "dd.privacy-sensitive", text: "$500.00"
      assert_select "p", text: I18n.t("zakah.result.valued_on", date: I18n.l(HAWL_ANNIVERSARY_ON, format: :long))
      assert_select "a[href=?]", "https://www.islamweb.net/en/fatwa/470932/"
    end
    assert_select ".translation_missing", count: 0
  end

  test "the dialog reads stored prices and queues no download" do
    assert_no_enqueued_jobs(only: Zakah::PriceHistoryImportJob) { get zakah_calculation_path }

    assert_response :success
  end

  test "with nothing due there is no receipt" do
    get zakah_calculation_path

    assert_response :success
    assert_select "[data-zakah-calculation=not_due]", text: I18n.t("zakah.calculations.show.not_due")
    assert_select "section[data-zakah-calculation]", count: 0
    assert_select "dialog", text: /\$/, count: 0
  end

  test "the page links to the dialog only when zakah is due" do
    get zakah_path
    assert_select "a[href=?]", zakah_calculation_path, count: 0

    travel_to_family_day(@user, HAWL_TODAY)
    seed_anniversary_example(@user)
    @user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)

    get zakah_path

    assert_select "[data-zakah-step=result] a[href=?][data-turbo-frame=modal]", zakah_calculation_path,
                  text: I18n.t("zakah.result.how_calculated")
  end

  test "redirects users without preview access" do
    set_preferences("preview_features_enabled" => false)

    get zakah_calculation_path

    assert_redirected_to root_path
    assert_equal I18n.t("preview.not_enabled"), flash[:alert]
  end

  test "redirects users who have not turned zakah on" do
    set_preferences("zakah_enabled" => false)

    get zakah_calculation_path

    assert_redirected_to root_path
    assert_equal I18n.t("zakah.not_enabled"), flash[:alert]
  end

  private
    def set_preferences(prefs)
      @user.update!(preferences: (@user.preferences || {}).merge(prefs))
    end

    def within_part(key, &block)
      assert_select("section[data-zakah-calculation=#{key}]", &block)
    end
end
