require "test_helper"

class Zakah::MadhabsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    sign_in @user
  end

  test "edit offers the four schools in the modal with Maliki selected by default" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get edit_zakah_madhab_path, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "turbo-frame#modal dialog form[action=?][data-turbo-frame=_top]", zakah_madhab_path do
      assert_equal %w[hanafi maliki shafii hanbali], css_select("[role=option]").map { |option| option["data-value"] }
      assert_select "[role=option][aria-selected=true]", text: "Maliki (default)", count: 1
    end
    assert_nil @user.reload.zakah_setting
  end

  test "edit offers saved custom rules even when following a school" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahSetting.create!(user: @user, madhab: "hanafi", custom_madhab_name: "Family rules", custom_rules: { debt_method: "none" })

    get edit_zakah_madhab_path, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "[role=option][data-value=custom]", text: "Family rules", count: 1
    assert_select "[role=option][aria-selected=true]", text: "Hanafi", count: 1
  end

  test "update saves the madhab" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    patch zakah_madhab_path, params: { zakah_setting: { madhab: "hanafi" } }

    assert_redirected_to zakah_path
    assert_equal I18n.t("zakah.madhabs.update.saved"), flash[:notice]
    assert_equal "hanafi", @user.reload.zakah_setting.madhab
  end

  test "an unknown madhab is not saved" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahSetting.create!(user: @user, madhab: "maliki")

    patch zakah_madhab_path, params: { zakah_setting: { madhab: "unknown" } }

    assert_redirected_to zakah_path
    assert_equal I18n.t("zakah.madhabs.update.invalid"), flash[:alert]
    assert_equal "maliki", @user.reload.zakah_setting.madhab
  end

  test "Islamweb can't be picked as a madhab" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahSetting.create!(user: @user, madhab: "hanafi")

    patch zakah_madhab_path, params: { zakah_setting: { madhab: "islamweb" } }

    assert_redirected_to zakah_path
    assert_equal I18n.t("zakah.madhabs.update.invalid"), flash[:alert]
    assert_equal "hanafi", @user.reload.zakah_setting.madhab
  end

  test "edit and update are gated when zakah is off" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    get edit_zakah_madhab_path
    assert_redirected_to root_path

    patch zakah_madhab_path, params: { zakah_setting: { madhab: "hanafi" } }

    assert_redirected_to root_path
    assert_nil @user.reload.zakah_setting
  end

  private
    def set_preferences(prefs)
      @user.update!(preferences: (@user.preferences || {}).merge(prefs))
    end
end
