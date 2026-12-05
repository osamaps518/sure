require "application_system_test_case"
require_relative "../support/zakah_walk_test_helper"

class ZakahTest < ApplicationSystemTestCase
  include ZakahWalkTestHelper

  STEPS = %w[assets total debts nisab hawl result].freeze

  setup do
    @user = users(:family_admin)
    @user.update!(locale: "en", preferences: (@user.preferences || {}).merge(
      "preview_features_enabled" => true,
      "zakah_enabled" => false
    ))
    # The page reads stored rates only; Zakah::PriceHistoryImportJob downloads what is missing.
    ExchangeRate.expects(:find_or_fetch_rate).never
  end

  test "a preview user turns Zakah on in preferences and opens it from the nav" do
    sign_in @user
    visit settings_preferences_path

    find("label[for='user_zakah_enabled']").click
    # The form auto-submits; wait for the save before leaving the page.
    wait_until { @user.reload.zakah_enabled? }
    assert @user.zakah_enabled?

    visit root_path
    nav_link = find("nav > ul > li:has(> a[href='#{portfolio_path}']) + li > a[href='#{zakah_path}']",
                    text: I18n.t("layouts.application.nav.zakah"))
    nav_link.click

    assert_selector "h1", text: I18n.t("zakah.show.title")
    assert_equal STEPS, rendered_steps
    within("[data-zakah-step=result]") { assert_text I18n.t("zakah.estimate_incomplete") }
  end

  test "confirming a found hawl, editing the date, and seeing a reset from balance history" do
    travel_to_family_day(@user, HAWL_TODAY)
    @user.family.update!(date_format: "%d.%m.%Y")
    account = seed_anniversary_example(@user)
    enable_zakah
    sign_in @user
    visit zakah_path

    within("[data-zakah-step=hawl]") do
      assert_selector "[data-zakah-hawl=found] dd", text: "26.06.2025"
      assert_selector "[data-zakah-hawl=anniversary]",
                      text: "With this start date, your hawl anniversary is 16.06.2026 (1 Muharram 1448 AH)."
      assert_button "Confirm this date"
    end
    within("[data-zakah-step=result]") do
      assert_text "Estimate incomplete"
      assert_text "Confirm your hawl start date to finish the estimate."
      assert_no_text "$"
    end

    within("[data-zakah-step=hawl]") { click_button "Confirm this date" }
    assert_selector "[data-zakah-step=hawl] [data-zakah-hawl=start] dd", text: "26.06.2025 (1 Muharram 1447 AH)"
    assert_equal HAWL_START_ON, @user.reload.zakah_setting.hawl_start_on
    within("[data-zakah-step=result]") do
      assert_text "$500.00"
      assert_text "Valued on June 16, 2026"
    end

    within("[data-zakah-step=hawl]") { click_link I18n.t("zakah.hawl.open_form") }
    within("dialog[open]") do
      field = find("input[type=date][name='zakah_setting[hawl_start_on]']")
      execute_script("arguments[0].value = arguments[1]", field, HAWL_ANNIVERSARY_ON.iso8601)
      assert_equal HAWL_ANNIVERSARY_ON.iso8601, field.value
      click_button "Save"
    end
    within("[data-zakah-step=result]") do
      assert_text "Hawl completes on June 06, 2027."
      assert_no_text "$"
    end
    assert_selector "[data-zakah-step=hawl] [data-zakah-hawl=anniversary]",
                    text: "Hawl completes on 06.06.2027 (1 Muharram 1449 AH)."

    account.balances.find_by!(date: HAWL_TODAY, currency: account.currency).destroy!
    create_balance(account: account, date: HAWL_TODAY, balance: 400)
    visit zakah_path

    within("[data-zakah-step=hawl] [data-zakah-hawl=reset]") do
      assert_text "Your start date of 16.06.2026 no longer counts."
      assert_text "On 17.06.2026, your net wealth was $400.00, below the nisab of $595.00."
    end
    within("[data-zakah-step=result]") do
      assert_text "Below nisab today. No zakah is due for the current hawl."
      assert_no_text "$"
    end
  end

  test "each feature form opens in the modal from its step" do
    enable_zakah
    sign_in @user
    visit zakah_path

    [
      [ "assets", "zakah.assets.open_form", "zakah.accounts.edit.title" ],
      [ "debts", "zakah.debts.open_form", "zakah.debts.edit.title" ],
      [ "hawl", "zakah.hawl.open_form", "zakah.hawl.edit.title" ]
    ].each do |step, link_key, title_key|
      within("[data-zakah-step=#{step}]") { click_link I18n.t(link_key) }

      within("dialog[open]") do
        assert_text I18n.t(title_key)
        click_button I18n.t("shared.cancel")
      end
      assert_no_selector "dialog[open]"
    end
  end

  test "the zakah due opens how it was calculated" do
    travel_to_family_day(@user, HAWL_TODAY)
    seed_anniversary_example(@user)
    @user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)
    enable_zakah
    sign_in @user
    visit zakah_path

    within("[data-zakah-step=result]") { click_link I18n.t("zakah.result.how_calculated") }

    within("dialog[open]") do
      assert_text I18n.t("zakah.calculations.show.title")
      within("[data-zakah-calculation=net]") { assert_text "$20,000.00" }
      within("[data-zakah-calculation=nisab]") { assert_text "The nisab is $595.00" }
      within("[data-zakah-calculation=rate]") do
        assert_text "$20,000.00 × 2.5%"
        assert_text "$500.00"
      end
    end
  end

  private
    def enable_zakah
      @user.update!(preferences: @user.preferences.merge("zakah_enabled" => true))
    end

    def rendered_steps
      assert_selector "[data-zakah-step]", count: STEPS.size
      all("[data-zakah-step]").map { |step| step["data-zakah-step"] }
    end
end
