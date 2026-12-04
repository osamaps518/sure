require "test_helper"

class ZakahControllerTest < ActionDispatch::IntegrationTest
  include BalanceTestHelper
  include ZakahTestHelper

  setup do
    @user = users(:family_admin)
    sign_in @user
    ensure_tailwind_build
  end

  test "redirects users without preview access, even with zakah on" do
    set_preferences("preview_features_enabled" => false, "zakah_enabled" => true)

    get zakah_path

    assert_redirected_to root_path
    assert_equal I18n.t("preview.not_enabled"), flash[:alert]
  end

  test "the preview gate runs before the zakah gate" do
    set_preferences("preview_features_enabled" => false, "zakah_enabled" => false)

    get zakah_path

    assert_redirected_to root_path
    assert_equal I18n.t("preview.not_enabled"), flash[:alert]
  end

  test "redirects preview users who have not turned zakah on" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    get zakah_path

    assert_redirected_to root_path
    assert_equal I18n.t("zakah.not_enabled"), flash[:alert]
  end

  test "renders the six steps in order for preview users with zakah on" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get zakah_path

    assert_response :success
    assert_select "h1", text: I18n.t("zakah.show.title")
    assert_select "header span[title=?]", I18n.t("shared.preview")
    assert_equal %w[assets total debts nisab hawl result], css_select("[data-zakah-step]").map { |step| step["data-zakah-step"] }
    not_built = /#{Regexp.escape(I18n.t("zakah.gaps.not_built"))}/
    %w[nisab hawl result].each { |step| assert_select "[data-zakah-step=?]", step, text: not_built }
    %w[assets total debts].each { |step| assert_select "[data-zakah-step=?]", step, text: not_built, count: 0 }
    [ edit_zakah_accounts_path, edit_zakah_debts_path, edit_zakah_hawl_path ].each do |path|
      assert_select "a[href=?][data-turbo-frame=modal]", path
    end
    assert_select "[data-zakah-step=debts] a[href=?][target=_blank]", "https://www.islamweb.net/ar/fatwa/119873/"
    assert_select "[data-zakah-step=total] a[href=?]", "https://www.islamweb.net/en/fatwa/401332/"
  end

  test "steps 1 to 3 show each account, the total without interest, and the debts after surplus" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    include_account!(@user, accounts(:depository), interest_amount: 100)
    include_account!(@user, accounts(:property), asset_kind: "not_for_resale", debt_offset: "surplus")
    include_account!(@user, accounts(:loan))
    include_account!(@user, accounts(:crypto))
    today = Date.current
    { depository: 10_000, property: 3_000, loan: 5_000, crypto: 700 }.each do |name, balance|
      account = accounts(name)
      account.balances.where(date: ..today).delete_all
      create_balance(account: account, date: today, balance: balance)
    end

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=assets]" do
      assert_select "dt", text: accounts(:depository).name
      assert_select "dd", text: /#{Regexp.escape(I18n.t("zakah.roles.review", ruling: I18n.t("zakah.rulings.crypto")))}/
      assert_select "a[href=?][target=_blank]", "https://www.islamweb.net/en/fatwa/525448/"
      assert_select "li", text: I18n.t("zakah.gaps.needs_review", subject: accounts(:crypto).name)
    end
    assert_select "[data-zakah-step=total] [data-zakah-figure=zakatable_total] dd", text: I18n.t("zakah.unknown_amount")
    assert_select "[data-zakah-step=total] [data-zakah-figure=earned_interest] dd", text: "$100.00"
    assert_select "[data-zakah-step=debts]" do
      assert_select "dt", text: accounts(:loan).name
      assert_select "[data-zakah-figure=eligible_debt] dd", text: "$5,000.00"
      assert_select "[data-zakah-figure=surplus_assets] dd", text: "$3,000.00"
    end
  end

  test "reading the page creates no zakah setting" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    assert_no_difference("ZakahSetting.count") { get zakah_path }

    assert_response :success
  end

  test "the nav has no Zakah entry without preview access" do
    set_preferences("preview_features_enabled" => false, "zakah_enabled" => true)

    get root_path

    assert_response :success
    assert_select "a[href=?]", zakah_path, count: 0
  end

  test "the nav has no Zakah entry until zakah is turned on" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    get root_path

    assert_response :success
    assert_select "a[href=?]", zakah_path, count: 0
  end

  test "the nav shows Zakah under Portfolio, desktop only, with the preview dot" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get root_path

    assert_response :success
    desktop = css_select("nav > ul > li > a").map { |link| link["href"] }
    assert_includes desktop.each_cons(2).to_a, [ portfolio_path, zakah_path ]
    assert_select "nav > ul > li > a[href=?]", zakah_path do
      assert_select "p", text: I18n.t("layouts.application.nav.zakah")
      assert_select "span[role=img][title=?]", I18n.t("shared.preview")
    end
    assert_select "nav[data-viewport-target=bottomNav] a[href=?]", zakah_path, count: 0
  end

  private
    def set_preferences(prefs)
      @user.update!(preferences: (@user.preferences || {}).merge(prefs))
    end
end
