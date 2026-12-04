require "test_helper"

class Zakah::DebtsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    sign_in @user
    ensure_tailwind_build
  end

  test "edit and update redirect users without preview access" do
    set_preferences("preview_features_enabled" => false, "zakah_enabled" => true)

    get edit_zakah_debts_path
    assert_redirected_to root_path
    assert_equal I18n.t("preview.not_enabled"), flash[:alert]

    patch zakah_debts_path
    assert_redirected_to root_path
    assert_equal I18n.t("preview.not_enabled"), flash[:alert]
  end

  test "edit and update redirect preview users who have not turned zakah on" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    get edit_zakah_debts_path
    assert_redirected_to root_path
    assert_equal I18n.t("zakah.not_enabled"), flash[:alert]

    patch zakah_debts_path
    assert_redirected_to root_path
    assert_equal I18n.t("zakah.not_enabled"), flash[:alert]
  end

  test "edit in a modal frame leaves the frame for users without preview access" do
    set_preferences("preview_features_enabled" => false, "zakah_enabled" => true)

    get edit_zakah_debts_path, headers: { "Turbo-Frame" => "modal" }

    assert_leaves_frame I18n.t("preview.not_enabled")
  end

  test "edit in a modal frame leaves the frame for users who have not turned zakah on" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    get edit_zakah_debts_path, headers: { "Turbo-Frame" => "modal" }

    assert_leaves_frame I18n.t("zakah.not_enabled")
  end

  test "edit opens the form in the modal" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get edit_zakah_debts_path, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "turbo-frame#modal", count: 1
    assert_select "turbo-frame#modal dialog form[action=?][data-turbo-frame=_top]", zakah_debts_path
    assert_select "turbo-frame#modal form input[name=_method][value=patch]"
  end

  test "a direct visit to edit has one modal frame" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get edit_zakah_debts_path

    assert_response :success
    assert_select "#modal", count: 1
    assert_select "dialog form[action=?]", zakah_debts_path
  end

  test "edit lists liabilities, and only ticked assets that can hold non-zakatable value" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:property), included: true, asset_kind: "not_for_resale")
    ZakahAccountSetting.create!(user: @user, account: accounts(:vehicle), included: false)
    ZakahAccountSetting.create!(user: @user, account: accounts(:depository), included: true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:investment), included: true, asset_kind: "long_term_fixed")

    get edit_zakah_debts_path

    assert_response :success
    loan = accounts(:loan)
    assert_select "[data-zakah-account=?] input[type=checkbox][name=?]", loan.id, "accounts[#{loan.id}][included]"
    assert_select "[data-zakah-account=?] input[name=?]", loan.id, "accounts[#{loan.id}][interest_amount]"
    assert_select "select[name=?]", "accounts[#{accounts(:property).id}][debt_offset]"
    assert_select "select[name=?]", "accounts[#{accounts(:investment).id}][debt_offset]"
    assert_select "[data-zakah-account=?]", accounts(:vehicle).id, count: 0
    assert_select "[data-zakah-account=?]", accounts(:depository).id, count: 0
  end

  test "update saves included and interest owed for liabilities, and debt_offset for ticked assets" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:property), included: true, asset_kind: "not_for_resale")

    patch zakah_debts_path, params: { accounts: {
      accounts(:loan).id => { included: "1", interest_amount: "300" },
      accounts(:property).id => { debt_offset: "surplus" }
    } }

    assert_redirected_to zakah_path
    assert_equal I18n.t("zakah.debts.update.saved"), flash[:notice]
    loan = ZakahAccountSetting.find_by!(user: @user, account: accounts(:loan))
    assert loan.included
    assert_equal BigDecimal("300"), loan.interest_amount
    assert_equal "surplus", ZakahAccountSetting.find_by!(user: @user, account: accounts(:property)).debt_offset
  end

  test "update never ticks an asset nor changes its kind" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    property = ZakahAccountSetting.create!(user: @user, account: accounts(:property), included: true, asset_kind: "not_for_resale")

    patch zakah_debts_path, params: { accounts: {
      accounts(:property).id => { asset_kind: "for_resale", included: "0", debt_offset: "personal_need" },
      accounts(:depository).id => { included: "1", debt_offset: "surplus" },
      accounts(:loan).id => { debt_offset: "surplus" }
    } }

    property.reload
    assert property.included
    assert_equal "not_for_resale", property.asset_kind
    assert_equal "personal_need", property.debt_offset
    assert_not ZakahAccountSetting.exists?(user: @user, account: accounts(:depository)),
               "a depository is zakatable and never offered as surplus"
    assert_nil ZakahAccountSetting.find_by(user: @user, account: accounts(:loan))&.debt_offset
  end

  test "an invalid answer saves nothing and re-renders the form" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:property), included: true, asset_kind: "not_for_resale")

    patch zakah_debts_path, params: { accounts: {
      accounts(:loan).id => { included: "1", interest_amount: "-5" },
      accounts(:property).id => { debt_offset: "surplus" }
    } }

    assert_response :unprocessable_entity
    assert_not ZakahAccountSetting.exists?(user: @user, account: accounts(:loan))
    assert_nil ZakahAccountSetting.find_by!(user: @user, account: accounts(:property)).debt_offset
  end

  private
    def assert_leaves_frame(alert)
      assert_response :success
      assert_select "turbo-frame#modal turbo-stream[action=redirect][target=?]", root_path
      assert_equal alert, flash[:alert]
    end

    def set_preferences(prefs)
      @user.update!(preferences: (@user.preferences || {}).merge(prefs))
    end
end
