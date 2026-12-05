require "test_helper"

class Zakah::CustomMadhabsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    sign_in @user
    ensure_tailwind_build
  end

  test "edit opens the rules form in the modal" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get edit_zakah_custom_madhab_path, headers: { "Turbo-Frame" => "modal" }

    assert_response :success
    assert_select "turbo-frame#modal dialog form[action=?]", zakah_custom_madhab_path
    assert_select "input[type=radio][name=?][value=at_ends]", "zakah_setting[custom_rules][hawl_break]"
  end

  test "update saves the name and choices and switches to the user's rules" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    patch zakah_custom_madhab_path, params: { zakah_setting: {
      custom_madhab_name: "Family rules", custom_rules: { worn_jewelry: "counted", debt_method: "none" }
    } }

    assert_redirected_to zakah_path
    setting = @user.reload.zakah_setting
    assert_equal "custom", setting.madhab
    assert_equal "Family rules", setting.custom_madhab_name
    assert_equal({ "worn_jewelry" => "counted", "debt_method" => "none" }, setting.custom_rules)
    assert_equal :market_value, setting.rules.assets.fetch(:worn_jewelry).value
  end

  test "an unknown option is rejected" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahSetting.create!(user: @user)

    patch zakah_custom_madhab_path, params: { zakah_setting: { custom_rules: { debt_method: "half" } } }

    assert_response :unprocessable_entity
    setting = @user.reload.zakah_setting
    assert_equal "islamweb", setting.madhab
    assert_equal({}, setting.custom_rules)
  end

  test "edit and update are gated when zakah is off" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => false)

    get edit_zakah_custom_madhab_path
    assert_redirected_to root_path

    patch zakah_custom_madhab_path, params: { zakah_setting: { custom_rules: { debt_method: "none" } } }
    assert_redirected_to root_path
    assert_nil @user.reload.zakah_setting
  end

  private
    def set_preferences(prefs)
      @user.update!(preferences: (@user.preferences || {}).merge(prefs))
    end
end
