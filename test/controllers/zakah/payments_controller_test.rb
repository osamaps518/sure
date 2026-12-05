require "test_helper"
require_relative "../../support/zakah_walk_test_helper"

class Zakah::PaymentsControllerTest < ActionDispatch::IntegrationTest
  include ZakahWalkTestHelper

  setup do
    Balance.delete_all
    @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true, "zakah_enabled" => true))
    travel_to_family_day(@user, HAWL_TODAY)
    sign_in @user
    ensure_tailwind_build
  end

  test "the page rolls the hawl over, and marking paid then undoing keeps the hawl dates" do
    seed_anniversary_example(@user)
    setting = @user.create_zakah_setting!
    assert setting.confirm_hawl_start(HAWL_START_ON)
    confirmed_at = setting.reload.hawl_confirmed_at
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)

    get zakah_path

    assert_response :success
    year = @user.zakah_years.sole
    assert_select "##{dom_id(year)}[data-zakah-year=due]", text: /\$500\.00/
    assert_select "[data-zakah-summary=due] span", text: I18n.t("zakah.history.status.due")
    assert_select "[data-zakah-summary=due] [data-zakah-headline]", text: "$500.00"

    post zakah_year_payment_path(year)
    assert_redirected_to zakah_path
    assert year.reload.paid?

    get zakah_path
    assert_select "##{dom_id(year)}[data-zakah-year=paid]"
    assert_select "[data-zakah-summary=due] span", text: I18n.t("zakah.history.status.paid")
    assert_select "[data-zakah-summary=due] [data-zakah-headline]", text: "$500.00"

    delete zakah_year_payment_path(year)
    assert_redirected_to zakah_path
    assert_not year.reload.paid?
    assert_equal HAWL_START_ON, setting.reload.hawl_start_on
    assert_equal confirmed_at, setting.hawl_confirmed_at
    assert_equal HAWL_ANNIVERSARY_ON, Zakah::Hawl.new(@user).saved_start_on
  end

  test "a year with no known amount can't be marked paid" do
    year = @user.zakah_years.create!(anniversary_on: HAWL_ANNIVERSARY_ON)

    post zakah_year_payment_path(year)

    assert_redirected_to zakah_path
    assert_equal I18n.t("zakah.payments.create.unknown_amount"), flash[:alert]
    assert_not year.reload.paid?
  end

  test "another user's year is not found" do
    year = users(:family_member).zakah_years.create!(anniversary_on: HAWL_ANNIVERSARY_ON, due_amount: 500, currency: "USD")

    post zakah_year_payment_path(year)
    assert_response :not_found

    delete zakah_year_payment_path(year)
    assert_response :not_found
    assert_not year.reload.paid?
  end
end
