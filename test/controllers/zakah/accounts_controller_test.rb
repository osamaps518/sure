require "test_helper"

class Zakah::AccountsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    sign_in @user
    ensure_tailwind_build
  end

  test "edit and update redirect users without preview access" do
    set_preferences("preview_features_enabled" => false, "zakah_enabled" => true)

    get edit_zakah_accounts_path
    assert_redirected_to root_path
    assert_equal I18n.t("preview.not_enabled"), flash[:alert]

    patch zakah_accounts_path
    assert_redirected_to root_path
    assert_equal I18n.t("preview.not_enabled"), flash[:alert]
  end

  test "edit and update redirect preview users who have not turned zakah on" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    get edit_zakah_accounts_path
    assert_redirected_to root_path
    assert_equal I18n.t("zakah.not_enabled"), flash[:alert]

    patch zakah_accounts_path
    assert_redirected_to root_path
    assert_equal I18n.t("zakah.not_enabled"), flash[:alert]
  end

  test "edit in a modal frame leaves the frame for users without preview access" do
    set_preferences("preview_features_enabled" => false, "zakah_enabled" => true)

    get edit_zakah_accounts_path, headers: { "Turbo-Frame" => "modal" }

    assert_leaves_frame I18n.t("preview.not_enabled")
  end

  test "edit in a modal frame leaves the frame for users who have not turned zakah on" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    get edit_zakah_accounts_path, headers: { "Turbo-Frame" => "modal" }

    assert_leaves_frame I18n.t("zakah.not_enabled")
  end

  test "edit opens the form in the modal" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get edit_zakah_accounts_path, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "turbo-frame#modal", count: 1
    assert_select "turbo-frame#modal dialog form[action=?][data-turbo-frame=_top]", zakah_accounts_path
    assert_select "turbo-frame#modal form input[name=_method][value=patch]"
  end

  test "a direct visit to edit has one modal frame" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get edit_zakah_accounts_path

    assert_response :success
    assert_select "#modal", count: 1
    assert_select "dialog form[action=?]", zakah_accounts_path
  end

  test "edit lists the user's asset accounts, with a kind picker where one applies" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    investment = accounts(:investment)

    get edit_zakah_accounts_path

    assert_response :success
    assert_select "[data-zakah-account=?] select[name=?]", investment.id, "accounts[#{investment.id}][asset_kind]"
    assert_select "[data-zakah-account=?] input[type=checkbox][name=?]", investment.id, "accounts[#{investment.id}][included]"
    assert_select "[data-zakah-account=?] input[name=?]", investment.id, "accounts[#{investment.id}][interest_amount]"
    assert_select "[data-zakah-account=?] select", accounts(:depository).id, count: 0
    assert_select "[data-zakah-account=?]", accounts(:credit_card).id, count: 0
  end

  test "edit shows the user's saved answers" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    investment = accounts(:investment)
    ZakahAccountSetting.create!(user: @user, account: investment, included: true, asset_kind: "mutual_fund")

    get edit_zakah_accounts_path

    assert_select "input[type=checkbox][name=?][checked]", "accounts[#{investment.id}][included]"
    assert_select "select[name=?] option[selected][value=mutual_fund]", "accounts[#{investment.id}][asset_kind]"
  end

  test "edit lists only accounts the user can open" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    member = users(:family_member)
    sign_in member
    member.update!(preferences: (member.preferences || {}).merge("preview_features_enabled" => true, "zakah_enabled" => true))

    get edit_zakah_accounts_path

    assert_select "[data-zakah-account=?]", accounts(:depository).id, count: 1
    assert_select "[data-zakah-account=?]", accounts(:investment).id, count: 0
  end

  test "update saves included, asset kind and interest for the user's asset accounts" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    investment = accounts(:investment)

    patch zakah_accounts_path, params: { accounts: {
      investment.id => { included: "1", asset_kind: "trading", interest_amount: "12.5" }
    } }

    assert_redirected_to zakah_path
    assert_equal I18n.t("zakah.accounts.update.saved"), flash[:notice]
    row = ZakahAccountSetting.find_by!(user: @user, account: investment)
    assert row.included
    assert_equal "trading", row.asset_kind
    assert_equal BigDecimal("12.5"), row.interest_amount
  end

  test "update never writes debt_offset, a liability, or an account the user can't open" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    other_family_account = Account.where.not(family: @user.family).first

    patch zakah_accounts_path, params: { accounts: {
      accounts(:property).id => { included: "1", debt_offset: "surplus" },
      accounts(:credit_card).id => { included: "1" },
      (other_family_account&.id || "missing") => { included: "1" }
    } }

    assert_redirected_to zakah_path
    assert_nil ZakahAccountSetting.find_by!(user: @user, account: accounts(:property)).debt_offset
    assert_not ZakahAccountSetting.exists?(account: accounts(:credit_card))
    assert_not ZakahAccountSetting.exists?(account: other_family_account) if other_family_account
  end

  test "update never writes another user's account, even in the same family" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    member = users(:family_member)
    sign_in member
    member.update!(preferences: (member.preferences || {}).merge("preview_features_enabled" => true, "zakah_enabled" => true))

    patch zakah_accounts_path, params: { accounts: { accounts(:investment).id => { included: "1", asset_kind: "trading" } } }

    assert_redirected_to zakah_path
    assert_not ZakahAccountSetting.exists?(user: member, account: accounts(:investment))
  end

  test "an asset kind that doesn't fit the account re-renders the form and saves nothing" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    assert_no_difference "ZakahAccountSetting.count" do
      patch zakah_accounts_path, params: { accounts: {
        accounts(:investment).id => { included: "1", asset_kind: "trading" },
        accounts(:depository).id => { included: "1", asset_kind: "trading" }
      } }
    end

    assert_response :unprocessable_entity
    assert_select "dialog form[action=?]", zakah_accounts_path
  end

  test "update never touches zakah settings" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    setting = ZakahSetting.create!(user: @user, hawl_start_on: Date.new(2026, 1, 1))

    patch zakah_accounts_path, params: { zakah_setting: { hawl_start_on: "2025-01-01" } }

    assert_redirected_to zakah_path
    assert_equal Date.new(2026, 1, 1), setting.reload.hawl_start_on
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
