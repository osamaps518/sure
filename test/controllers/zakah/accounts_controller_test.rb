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
    assert_select "turbo-frame#modal p", text: I18n.t("zakah.accounts.edit.description_with_offsets")
    assert_select "turbo-frame#modal tbody input[type=checkbox]:not([checked])"
    assert_select "turbo-frame#modal a[href=?]", new_account_path, count: 0
  end

  test "without surplus-first debts the form doesn't ask for exempt assets" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Zakah::Madhabs::Islamweb.any_instance.stubs(:debts).returns(Zakah::Ruling.new(value: { method: :full }, sources: []))

    get edit_zakah_accounts_path, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "turbo-frame#modal p", text: I18n.t("zakah.accounts.edit.description")
    assert_select "turbo-frame#modal p", text: /exempt assets/, count: 0
  end

  test "an empty accounts form links to the account type chooser" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    @user.family.accounts.update_all(status: "disabled")

    get edit_zakah_accounts_path, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "turbo-frame#modal p", text: /You have no accounts yet/ do
      assert_select "a[href=?][data-turbo-frame=modal]", new_account_path, text: "Add an account"
    end
    assert_select "turbo-frame#modal table", count: 0
  end

  test "a direct visit to edit has one modal frame" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get edit_zakah_accounts_path

    assert_response :success
    assert_select "#modal", count: 1
    assert_select "dialog form[action=?]", zakah_accounts_path
  end

  test "edit lists the accounts the user can open and see" do
    member = users(:family_member)
    sign_in member
    set_preferences_for(member, "preview_features_enabled" => true, "zakah_enabled" => true)

    get edit_zakah_accounts_path

    assert_select "input[type=checkbox][name=?]", "accounts[#{accounts(:depository).id}][included]"
    assert_select "input[type=checkbox][name=?]", "accounts[#{accounts(:credit_card).id}][included]"
    assert_select "input[type=checkbox][name=?]", "accounts[#{accounts(:investment).id}][included]", count: 0

    accounts(:depository).update_column(:status, "disabled")
    get edit_zakah_accounts_path

    assert_select "input[type=checkbox][name=?]", "accounts[#{accounts(:depository).id}][included]", count: 0
  end

  test "update ticks and unticks, writing only its own column" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    row = ZakahAccountSetting.create!(user: @user, account: accounts(:credit_card), included: true)

    patch zakah_accounts_path, params: { accounts: {
      accounts(:depository).id => { included: "1", asset_kind: "trading", debt_offset: "surplus", user_id: users(:family_member).id },
      accounts(:credit_card).id => { included: "0" } } }

    assert_redirected_to zakah_path
    assert_equal I18n.t("zakah.accounts.update.saved"), flash[:notice]
    created = ZakahAccountSetting.find_by!(account: accounts(:depository))
    assert_equal @user, created.user
    assert_equal true, created.included
    assert_nil created.asset_kind
    assert_nil created.debt_offset
    assert_equal false, row.reload.included
  end

  test "edit offers kinds only where they apply" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    investment = accounts(:investment)
    type_hint = I18n.t("zakah.lines.type_ruling")
    pension_hint = I18n.t("zakah.lines.pension_hint")

    get edit_zakah_accounts_path

    %i[investment property other_asset].each do |name|
      assert_select "select[name=?]", "accounts[#{accounts(name).id}][asset_kind]"
    end
    %i[depository vehicle crypto credit_card].each do |name|
      assert_select "select[name=?]", "accounts[#{accounts(name).id}][asset_kind]", count: 0
    end
    assert_select "select[name=?] option[value=savings_gold]", "accounts[#{accounts(:other_asset).id}][asset_kind]",
                  text: "Gold kept as savings (can't be valued yet)"
    assert_select "tbody tr", text: /#{Regexp.escape(investment.name)}/ do
      assert_select "span", text: pension_hint
      assert_select "select[name=?]", "accounts[#{investment.id}][asset_kind]"
    end
    %i[depository vehicle credit_card].each do |name|
      assert_select "tbody tr", text: /#{Regexp.escape(accounts(name).name)}/ do
        assert_select "span", text: type_hint, count: 0
      end
    end
    assert_select "tbody tr", text: /#{Regexp.escape(accounts(:crypto).name)}/ do
      assert_select "span", text: I18n.t("zakah.treatments.review")
      assert_select "span", text: type_hint
    end

    investment.accountable.update!(subtype: "401k")
    get edit_zakah_accounts_path

    assert_select "tbody tr", text: /#{Regexp.escape(investment.name)}/ do
      assert_select "select", count: 0
      assert_select "span", text: I18n.t("zakah.treatments.review")
      assert_select "span", text: type_hint
      assert_select "span", text: pension_hint, count: 0
    end

    investment.accountable.update!(subtype: "brokerage")
    get edit_zakah_accounts_path

    assert_select "tbody tr", text: /#{Regexp.escape(investment.name)}/ do
      assert_select "select[name=?]", "accounts[#{investment.id}][asset_kind]"
      assert_select "span", text: type_hint, count: 0
      assert_select "span", text: pension_hint, count: 0
    end
  end

  test "update saves a kind and drops one that doesn't apply" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    patch zakah_accounts_path, params: { accounts: {
      accounts(:investment).id => { included: "1", asset_kind: "trading" },
      accounts(:depository).id => { included: "1", asset_kind: "trading" } } }

    assert_equal "trading", ZakahAccountSetting.find_by!(account: accounts(:investment)).asset_kind
    assert_nil ZakahAccountSetting.find_by!(account: accounts(:depository)).asset_kind
  end

  test "an invalid kind saves nothing" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    assert_no_difference("ZakahAccountSetting.count") do
      patch zakah_accounts_path, params: { accounts: {
        accounts(:depository).id => { included: "1" },
        accounts(:property).id => { included: "1", asset_kind: "trading" } } }
    end

    assert_response :unprocessable_entity
    message = I18n.t("activerecord.errors.models.zakah_account_setting.attributes.asset_kind.wrong_account_type")
    assert_includes response.body, ERB::Util.html_escape(message)
  end

  test "update rejects an account the user can't open and saves nothing" do
    member = users(:family_member)
    sign_in member
    set_preferences_for(member, "preview_features_enabled" => true, "zakah_enabled" => true)

    assert_no_difference("ZakahAccountSetting.count") do
      patch zakah_accounts_path, params: { accounts: {
        accounts(:depository).id => { included: "1" }, accounts(:investment).id => { included: "1" } } }
    end

    assert_response :not_found
  end

  test "update with no accounts sent saves nothing" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    assert_no_difference("ZakahAccountSetting.count") { patch zakah_accounts_path }

    assert_response :redirect
  end

  test "two users' answers on one shared account stay apart" do
    member = users(:family_member)
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    set_preferences_for(member, "preview_features_enabled" => true, "zakah_enabled" => true)
    admin_row = ZakahAccountSetting.create!(user: @user, account: accounts(:depository), included: true)
    member_row = ZakahAccountSetting.create!(user: member, account: accounts(:depository), included: false)
    field = "accounts[#{accounts(:depository).id}][included]"

    assert_no_difference("ZakahAccountSetting.count") do
      sign_in member
      get edit_zakah_accounts_path
      assert_select "input[type=checkbox][name=?]:not([checked])", field

      patch zakah_accounts_path, params: { accounts: { accounts(:depository).id => { included: "1" } } }
      assert_equal true, member_row.reload.included
      assert_equal true, admin_row.reload.included
      assert_equal admin_row.updated_at, ZakahAccountSetting.find(admin_row.id).updated_at

      sign_in @user
      patch zakah_accounts_path, params: { accounts: { accounts(:depository).id => { included: "0" } } }
      assert_equal false, admin_row.reload.included
      assert_equal true, member_row.reload.included
    end
  end

  test "a share revoked while saving gives 404 and names nothing" do
    member = users(:family_member)
    sign_in member
    set_preferences_for(member, "preview_features_enabled" => true, "zakah_enabled" => true)
    invalid = ZakahAccountSetting.new(user: member, account: accounts(:depository))
    invalid.errors.add(:account, :inaccessible)
    ZakahAccountSetting.any_instance.stubs(:save!).raises(ActiveRecord::RecordInvalid.new(invalid))

    patch zakah_accounts_path, params: { accounts: { accounts(:depository).id => { included: "1" } } }

    assert_response :not_found
    assert_not_includes response.body, accounts(:depository).name
  end

  private
    def assert_leaves_frame(alert)
      assert_response :success
      assert_select "turbo-frame#modal turbo-stream[action=redirect][target=?]", root_path
      assert_equal alert, flash[:alert]
    end

    def set_preferences(prefs)
      set_preferences_for(@user, prefs)
    end

    def set_preferences_for(user, prefs)
      user.update!(preferences: (user.preferences || {}).merge(prefs))
    end
end
