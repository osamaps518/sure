require "test_helper"

class Zakah::MadhabsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    sign_in @user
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

  test "update is gated when zakah is off" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    patch zakah_madhab_path, params: { zakah_setting: { madhab: "hanafi" } }

    assert_redirected_to root_path
    assert_nil @user.reload.zakah_setting
  end

  private
    def set_preferences(prefs)
      @user.update!(preferences: (@user.preferences || {}).merge(prefs))
    end
end
