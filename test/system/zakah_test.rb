require "application_system_test_case"
require_relative "../support/zakah_walk_test_helper"

class ZakahTest < ApplicationSystemTestCase
  include ZakahWalkTestHelper

  STEPS = %w[assets total debts nisab hawl].freeze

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
    assert_selector "header + section[data-zakah-summary=incomplete] + ol"
  end

  test "confirming a found hawl, editing the date, and seeing a reset from balance history" do
    travel_to_family_day(@user, HAWL_TODAY)
    @user.family.update!(date_format: "%d.%m.%Y")
    account = seed_anniversary_example(@user)
    ExchangeRate.create!(from_currency: "AUD", to_currency: "USD", date: HAWL_ANNIVERSARY_ON, rate: 1)
    enable_zakah
    sign_in @user
    visit zakah_path

    within("[data-zakah-step=hawl]") do
      assert_selector "[data-zakah-hawl=found] dd", text: "26.06.2025"
      assert_selector "[data-zakah-hawl=anniversary]",
                      text: "With this start date, your hawl anniversary is 16.06.2026 (1 Muharram 1448 AH)."
      assert_button "Confirm this date"
    end
    within("[data-zakah-summary=incomplete]") do
      assert_text(/#{Regexp.escape(I18n.t("zakah.summary.status.incomplete"))}/i)
      assert_link I18n.t("zakah.summary.review_items", count: 1)
      assert_selector "[data-zakah-summary-net]", text: "$30,000.00"
      assert_selector "[data-zakah-family-food-text]", text: "Based on today's wealth, your zakah could feed 7 families for a month."
      click_link I18n.t("zakah.summary.review_hawl_date")
    end

    within("[data-zakah-step=hawl]") { click_button "Confirm this date" }
    within("[data-zakah-summary=due]") do
      assert_selector "[data-zakah-headline]", text: "$500.00"
      assert_selector "[data-zakah-family-food-text]", text: "Your zakah could feed 5 families for a month."
      assert_text "Hawl completed and valued on 16.06.2026 (1 Muharram 1448 AH)."
      assert_no_text I18n.t("zakah.summary.first_year_only")
    end
    assert_equal HAWL_START_ON, @user.reload.zakah_setting.hawl_start_on

    assert_selector "details#zakah-step-hawl:not([open])"
    find("#zakah-step-hawl > summary").send_keys(:enter)
    assert_selector "details#zakah-step-hawl[open] [data-zakah-hawl=start] dd", text: "16.06.2026 (1 Muharram 1448 AH)"
    within("[data-zakah-step=hawl]") { click_link I18n.t("zakah.hawl.open_form") }
    within("dialog[open]") do
      field = find("input[type=date][name='zakah_setting[hawl_start_on]']")
      execute_script("arguments[0].value = arguments[1]", field, HAWL_ANNIVERSARY_ON.iso8601)
      assert_equal HAWL_ANNIVERSARY_ON.iso8601, field.value
      click_button "Save"
    end
    within("[data-zakah-summary=due]") do
      assert_selector "[data-zakah-headline]", text: "$500.00"
      assert_text "Net zakatable wealth valued on 17.06.2026."
    end
    open_step("hawl")
    assert_selector "[data-zakah-step=hawl] [data-zakah-hawl=anniversary]",
                    text: "Hawl completes on 06.06.2027 (1 Muharram 1449 AH)."

    within("[data-zakah-year=due]") { click_button "Mark as paid" }
    assert_selector "[data-zakah-summary=hawl_pending] [data-zakah-headline]", text: "06.06.2027 (1 Muharram 1449 AH)"

    account.balances.find_by!(date: HAWL_TODAY, currency: account.currency).destroy!
    create_balance(account: account, date: HAWL_TODAY, balance: 400)
    visit zakah_path

    open_step("hawl")
    within("[data-zakah-step=hawl] [data-zakah-hawl=reset]") do
      assert_text "Your start date of 16.06.2026 no longer counts."
      assert_text "On 17.06.2026, your net wealth was $400.00, below the nisab of $595.00."
    end
    within("[data-zakah-summary=below_nisab]") do
      assert_text I18n.t("zakah.result.below_today")
      assert_selector "[data-zakah-headline]", text: I18n.t("zakah.summary.no_zakah_due")
      assert_no_selector "[data-zakah-valued-on]"
    end
  end

  test "review opens the owner step and a missing kind can be repaired in the accounts form" do
    enable_zakah
    account = accounts(:investment)
    ZakahAccountSetting.create!(user: @user, account: account, included: true)
    create_balance(account: account, date: Date.current, balance: 10_000, cash_balance: 5_000)
    sign_in @user
    visit zakah_path

    assert_selector "#zakah-step-assets[open]"
    find("#zakah-step-assets > summary").click
    assert_selector "#zakah-step-assets:not([open])"
    within("[data-zakah-summary]") { click_link I18n.t("zakah.summary.review_items", count: 2) }

    within("#zakah-step-assets[open] [data-zakah-gaps]") do
      assert_text I18n.t("zakah.gaps.missing_asset_kind", account: account.name)
      click_link I18n.t("zakah.gap_actions.choose_kind")
    end
    within("dialog[open]") { assert_text I18n.t("zakah.accounts.edit.title") }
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
      open_step(step)
      within("[data-zakah-step=#{step}]") { click_link I18n.t(link_key), match: :first }

      within("dialog[open]") do
        assert_text I18n.t(title_key)
        click_button I18n.t("shared.cancel")
      end
      assert_no_selector "dialog[open]"
    end
  end

  test "the debts step and form link straight to account selection and creation" do
    enable_zakah
    @user.family.accounts.update_all(status: "disabled")
    sign_in @user
    visit zakah_path

    open_step("debts")
    within("[data-zakah-step=debts]") { click_link I18n.t("zakah.debts.accounts_link") }
    within("dialog[open]") do
      assert_text I18n.t("zakah.accounts.edit.empty")
      click_button I18n.t("shared.cancel")
    end
    assert_no_selector "dialog[open]"

    within("[data-zakah-step=debts]") { click_link I18n.t("zakah.debts.open_form") }
    within("dialog[open]") do
      assert_text I18n.t("zakah.debts.edit.title")
      click_link I18n.t("zakah.debts.accounts_link")
    end
    within("dialog[open]") do
      assert_text I18n.t("zakah.accounts.edit.empty")
      click_link I18n.t("zakah.accounts.edit.add_account")
    end

    assert_selector "turbo-frame#modal dialog[open]", text: I18n.t("accounts.new.title")
  end

  private
    def open_step(key)
      find("details#zakah-step-#{key}:not([open]) > summary").click if has_selector?("details#zakah-step-#{key}:not([open])", wait: 0)
    end

    def enable_zakah
      @user.update!(preferences: @user.preferences.merge("zakah_enabled" => true))
    end

    def rendered_steps
      assert_selector "[data-zakah-step]", count: STEPS.size
      all("[data-zakah-step]").map { |step| step["data-zakah-step"] }
    end
end
