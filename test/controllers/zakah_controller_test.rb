require "test_helper"
require_relative "../support/zakah_walk_test_helper"

class ZakahControllerTest < ActionDispatch::IntegrationTest
  include ZakahWalkTestHelper

  setup do
    # Fixture balance rows set only `balance`; their end_balance reads 0.
    Balance.delete_all
    @user = users(:family_admin)
    sign_in @user
    ensure_tailwind_build
    # The page reads stored rates only; Zakah::PriceHistoryImportJob downloads what is missing.
    ExchangeRate.expects(:find_or_fetch_rate).never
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

  test "renders the summary and five ordered disclosures without citations" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)

    get zakah_path

    assert_response :success
    assert_select "h1", text: I18n.t("zakah.show.title")
    assert_select "header span[title=?]", I18n.t("shared.preview")
    assert_select "header + section[data-zakah-summary=incomplete] + ol > li > details[data-zakah-step]", count: 5
    assert_equal %w[assets total debts nisab hawl], css_select("details[data-zakah-step]").map { |step| step["data-zakah-step"] }
    assert_equal %w[assets nisab hawl], css_select("details[data-zakah-step][open]").map { |step| step["data-zakah-step"] }
    assert_select "[data-zakah-summary] a[href='#zakah-step-assets']", text: I18n.t("zakah.summary.review_items", count: 4)
    assert_select "[data-zakah-step=assets] li p", text: I18n.t("zakah.gaps.no_accounts_chosen")
    assert_select "[data-zakah-step=assets] [data-zakah-gaps] a", count: 0
    assert_select "[data-zakah-step=assets] a[href=?][data-turbo-frame=modal]", edit_zakah_accounts_path,
                  text: I18n.t("zakah.assets.open_form"), count: 1
    assert_debt_selection_link
    assert_select "[data-zakah-step=debts] dt", count: 0
    assert_select "[data-zakah-step=debts] p", text: I18n.t("zakah.debts.interest_owed_note"), count: 0
    assert_select "[data-zakah-step=hawl] li p", text: /Your wealth could not be compared with nisab on /
    assert_select "[data-zakah-step=nisab] li p", text: "Silver price unavailable for this date."
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl]", count: 0
    assert_select ".translation_missing", count: 0
    [ edit_zakah_accounts_path, edit_zakah_debts_path, edit_zakah_hawl_path ].each do |path|
      assert_select "a[href=?][data-turbo-frame=modal]", path
    end
    fatwa_links = "a[href*='islamweb.net'][href*='/fatwa/']"
    assert_equal css_select("[data-zakah-fitr=true] #{fatwa_links}").size, css_select(fatwa_links).size
  end

  test "Zakat al-Fitr totals the food, and shows a cash value only where the madhab allows it" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)

    get zakah_path(fitr_people: 4, fitr_price_per_kg: "2")

    assert_response :success
    assert_select "details[data-zakah-fitr=true][open]"
    assert_select "[data-zakah-fitr=food] dd", text: "12 kg"
    assert_select "input[name=fitr_people][value='4']"
    assert_select "[data-zakah-fitr=cash]", count: 0
    assert_select "input[name=fitr_price_per_kg]", count: 0

    ZakahSetting.create_or_find_by!(user: @user).update!(madhab: "hanafi")
    get zakah_path(fitr_people: 4, fitr_price_per_kg: "2")

    assert_select "[data-zakah-fitr=cash] dd", text: /24.00/
  end

  test "the summary can start a chat about the result or nisab" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)

    get zakah_path

    forms = css_select("[data-zakah-summary] form")
    questions = forms.map { |form| form.at_css("input[name='chat[content]']")["value"] }
    assert_equal [ I18n.t("zakah.ask.result"), I18n.t("zakah.ask.nisab") ], questions
    forms.zip(questions).each do |form, question|
      label = I18n.t("zakah.ask.label", question: question)
      assert_equal chats_path, form["action"]
      assert_equal "post", form["method"]
      assert_select form, "button[data-turbo-frame=sidebar_chat][data-action='app-layout#openRightSidebar'][aria-label=?]", label
      assert_select form, "button[data-turbo-frame=_top][aria-label=?]", label
    end

    assert_difference -> { @user.chats.count }, 1 do
      post forms.first["action"], params: { chat: { content: questions.first } }
    end
    chat = @user.reload.last_viewed_chat
    assert_redirected_to chat_path(chat, thinking: true)
    assert_equal questions.first, chat.messages.find_by!(type: "UserMessage").content
  end

  test "hides every ask button when the user has disabled AI chat" do
    @user.update!(ai_enabled: false)
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)

    get zakah_path

    assert_select "[data-zakah-summary=incomplete]"
    assert_select "main form[action=?]", chats_path, count: 0
  end

  test "the header opens the custom rules dialog from a single madhab button" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)

    get zakah_path

    assert_response :success
    assert_select "[data-controller=zakah-disclosures] > header" do
      assert_select "a", count: 1
      assert_select "a[href=?][data-turbo-frame=modal]", edit_zakah_custom_madhab_path, text: "Choose my madhab"
      assert_select "form", count: 0
    end
    assert_select "[data-zakah-rule-note]", count: 1
    assert_select "[data-zakah-fitr=true] [data-zakah-rule-note]", count: 1
  end

  test "step 4 lists each metal's price per gram and its quote date, or that it is missing" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    currency = @user.family.primary_currency_code
    quoted_on = Date.current - 2
    ExchangeRate.create!(from_currency: "XAU", to_currency: currency, date: quoted_on, rate: 3110.34768)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=nisab]", text: /#{Regexp.escape(I18n.t("zakah.nisab.explanation"))}/
    assert_select "[data-zakah-metal=gold]", text: /#{Regexp.escape(Money.new(100, currency).format)} per gram/
    date_format = @user.family.date_format
    shown_on = date_format.present? ? quoted_on.strftime(date_format) : I18n.l(quoted_on)
    assert_select "[data-zakah-metal=gold]", text: /#{Regexp.escape(shown_on)}/
    assert_select "[data-zakah-nisab-value=silver]", text: I18n.t("zakah.nisab.grams_value", grams: 595, amount: I18n.t("zakah.unknown_amount"))
  end

  test "step 4 shows both cached nisab values and the lower threshold without reloading quotes" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)
    currency = @user.family.primary_currency_code
    { "XAU" => 100, "XAG" => 1 }.each do |code, per_gram|
      ExchangeRate.create!(from_currency: code, to_currency: currency, date: Date.current,
                           rate: Zakah::MetalPrice::TROY_OUNCE_GRAMS * per_gram)
    end

    get zakah_path
    assert_response :success
    Zakah::MetalPrice.any_instance.expects(:all_between).never

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-metal=gold] dt", text: I18n.t("zakah.metals.gold")
    assert_select "dd [data-zakah-nisab-value=gold]", text: /85 g: #{Regexp.escape(Money.new(8_500, currency).format)}/
    assert_select "dd [data-zakah-nisab-value=silver]", text: /595 g: #{Regexp.escape(Money.new(595, currency).format)}/
    assert_select "[data-zakah-nisab=threshold]",
                  text: I18n.t("zakah.nisab.threshold.lower", amount: Money.new(595, currency).format, metal: "silver")
  end

  test "a page with missing price history queues its import without waiting" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    assert_enqueued_with(job: Zakah::PriceHistoryImportJob) { get zakah_path }

    assert_response :success
  end

  test "while price history downloads, step 4 says so instead of listing missing prices" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new(importing: true))

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-nisab=preparing]", text: /#{Regexp.escape(I18n.t("zakah.nisab.preparing.title"))}/
    assert_select "[data-zakah-nisab=preparing] a[href=?]", zakah_path
    %i[gold silver].each do |metal|
      message = I18n.t("zakah.gaps.missing_metal_quote", metal: I18n.t("zakah.metals.#{metal}"))
      assert_select "[data-zakah-gaps] li p", text: message, count: 0
    end
  end

  test "a failed import shows its retry deadline in the family's time zone until prices arrive" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    @user.family.update!(timezone: "Asia/Jerusalem")
    @user.update!(locale: "en")
    now = Time.utc(2026, 6, 17, 17)
    travel_to now
    sign_in @user
    today = now.in_time_zone(@user.family.resolved_time_zone).to_date
    seed_checking_balances(@user, today - 1 => 1_000)
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    ExchangeRate.stubs(:import_provider_rates).raises(Faraday::TimeoutError, "private provider detail")

    assert_enqueued_jobs(1, only: Zakah::PriceHistoryImportJob) { get zakah_path }

    assert_response :success
    assert_select "[data-zakah-nisab=preparing]"
    perform_enqueued_jobs(only: Zakah::PriceHistoryImportJob)
    assert_equal %w[AUD/USD XAG/USD XAU/USD],
                 DebugLogEntry.where(family: @user.family, source: "zakah_price_history").map { |entry| entry.metadata["pair"] }.sort

    2.times do
      travel 1.hour
      assert_no_enqueued_jobs(only: Zakah::PriceHistoryImportJob) { get zakah_path }

      assert_response :success
      assert_select "[data-zakah-nisab=preparing]", count: 0
      assert_select "[data-zakah-step=nisab] [data-zakah-nisab=retry]",
                    text: /Prices couldn't be downloaded\. The page will try again after June 18, 2026 02:00\./, count: 1
      assert_select "[data-zakah-step=nisab] li p", text: "Silver price unavailable for this date."
      assert_not_includes response.body, "private provider detail"
    end

    seed_metal_quotes(today - 1.year, today)
    assert_no_enqueued_jobs(only: Zakah::PriceHistoryImportJob) { get zakah_path }

    assert_response :success
    assert_select "[data-zakah-nisab=preparing], [data-zakah-nisab=retry]", count: 0
    assert_select "[data-zakah-nisab=threshold]", text: /\$595\.00/
  end

  test "a throttled historical FX window shows its retry notice with metal prices available" do
    enable_zakah_for_walk
    account = seed_anniversary_example(@user)
    account.update!(currency: "EUR")
    account.balances.update_all(currency: "EUR")
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: HAWL_TODAY, rate: 2)
    assert @user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    ExchangeRate.stubs(:import_provider_rates).with(has_entry(from: "AUD")).returns(0)
    ExchangeRate.expects(:import_provider_rates).with(has_entry(from: "EUR")).once.returns(0)

    perform_enqueued_jobs(only: Zakah::PriceHistoryImportJob) { get zakah_path }
    assert_no_enqueued_jobs(only: Zakah::PriceHistoryImportJob) { get zakah_path }

    assert_response :success
    assert_select "[data-zakah-nisab=threshold]", text: /\$595\.00/
    assert_select "[data-zakah-nisab=retry]", count: 1
    assert_select "[data-zakah-step=assets] li p",
                  text: I18n.t("zakah.gaps.missing_fx_rate", account: account.name, date: "16.06.2026")
  end

  test "preparing prices alone do not create a summary review action" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new(importing: true))
    seed_checking_balances(@user, Date.current - 1 => 1_000)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-summary=incomplete] span", text: I18n.t("zakah.nisab.preparing.title")
    assert_select "[data-zakah-summary] a[href^='#zakah-step-']", count: 0
    assert_select "[data-zakah-step][open]", count: 0
  end

  test "steps 1 and 2 show the ticked accounts and their total" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:depository), included: true)
    create_balance(account: accounts(:depository), date: Date.current, balance: 5000)

    get zakah_path

    assert_select "[data-zakah-step=assets]", text: /Checking Account/
    assert_select "[data-zakah-step=assets]", text: /\$5,000\.00/
    assert_select "[data-zakah-step=assets] tbody tr span", text: I18n.t("zakah.lines.type_ruling"), count: 0
    assert_select "[data-zakah-step=total]", text: /\$5,000\.00/
    assert_select "[data-zakah-step=total] [data-zakah-total-section=depository]" do
      assert_select "h3", text: I18n.t("zakah.total.sections.depository")
      assert_select "tbody th", text: /Checking Account/
      assert_select "tbody td.privacy-sensitive", text: "$5,000.00"
    end
    assert_select "[data-zakah-step=assets]", text: /#{Regexp.escape(I18n.t("zakah.assets.interest_note"))}/
  end

  test "step 1 asks for missing kinds" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:investment), included: true)
    create_balance(account: accounts(:investment), date: Date.current, balance: 10000, cash_balance: 5000)

    get zakah_path

    message = I18n.t("zakah.gaps.missing_asset_kind", account: accounts(:investment).name)
    assert_select "[data-zakah-gaps] li p", text: message, count: 1
    assert_select "[data-zakah-step=assets][open] [data-zakah-gaps]" do
      assert_select "p", text: message
      assert_select "a[href=?][data-turbo-frame=modal]", edit_zakah_accounts_path, text: I18n.t("zakah.gap_actions.choose_kind")
    end
    assert_select "[data-zakah-inherited-gaps=total] a[href='#zakah-step-assets']"
    assert_select "[data-zakah-step=assets] tbody tr span", text: I18n.t("zakah.lines.pension_hint")
  end

  test "assets explain the incomplete estimate for a pension and savings gold" do
    enable_zakah_for_walk
    pension = accounts(:investment)
    gold = accounts(:other_asset)
    pension.accountable.update!(subtype: "401k")
    ZakahAccountSetting.create!(user: @user, account: pension, included: true)
    ZakahAccountSetting.create!(user: @user, account: gold, included: true, asset_kind: "savings_gold")
    [ pension, gold ].each { |account| create_balance(account: account, date: HAWL_TODAY - 1, balance: 2_000) }
    seed_metal_quotes(HAWL_TODAY - 1.year, HAWL_TODAY)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=assets] [data-zakah-gaps]" do
      assert_select "li p", text: /#{Regexp.escape(pension.name)} has no settled ruling in this madhab yet. The estimate stays incomplete while this account is ticked\./, count: 1
      assert_select "li p", text: /#{Regexp.escape(gold.name)} is valued by its pure gold weight.*estimate stays incomplete while this account is ticked\./, count: 1
      assert_select "li p", text: /untick/i, count: 0
      [ pension, gold ].each do |account|
        assert_select "a[href=?]", account_path(account), text: I18n.t("zakah.gap_actions.view_account")
      end
    end
    assert_select "[data-zakah-step=assets] tbody tr", text: /#{Regexp.escape(pension.name)}/ do
      assert_select "span", text: I18n.t("zakah.treatments.review")
      assert_select "span", text: I18n.t("zakah.lines.type_ruling")
    end
    assert_select "[data-zakah-step=assets] tbody tr", text: /#{Regexp.escape(gold.name)}/ do
      assert_select "span", text: I18n.t("zakah.treatments.pure_gold_weight")
      assert_select "span", text: I18n.t("zakah.lines.type_ruling"), count: 0
    end
  end

  test "an investment with a kind and no subtype retains its kind-based treatment" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    investment = accounts(:investment)
    ZakahAccountSetting.create!(user: @user, account: investment, included: true, asset_kind: "trading")
    create_balance(account: investment, date: Date.current, balance: 5_000)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=assets] tbody tr", text: /#{Regexp.escape(investment.name)}/ do
      assert_select "span", text: I18n.t("zakah.treatments.market_value")
      assert_select "span", text: I18n.t("zakah.lines.pension_hint")
      assert_select "span", text: I18n.t("zakah.lines.type_ruling"), count: 0
    end
  end

  test "step 3 shows the debts, the surplus set against them and the amount deducted" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:depository), included: true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:credit_card), included: true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:vehicle), included: true, debt_offset: "surplus")
    create_balance(account: accounts(:depository), date: Date.current, balance: 20_000)
    create_balance(account: accounts(:credit_card), date: Date.current, balance: 15_000)
    create_balance(account: accounts(:vehicle), date: Date.current, balance: 10_000)

    get zakah_path

    step = "[data-zakah-step=debts]"
    assert_select step, text: /#{Regexp.escape(accounts(:credit_card).name)}/
    assert_select step, text: /#{Regexp.escape(accounts(:vehicle).name)}/
    assert_select step, text: /\$15,000\.00/
    assert_select step, text: /\$10,000\.00/
    assert_select step, text: /\$5,000\.00/
    assert_select step, text: /#{Regexp.escape(ERB::Util.html_escape(I18n.t("zakah.debts.interest_owed_note")))}|#{Regexp.escape(I18n.t("zakah.debts.interest_owed_note"))}/
    assert_select "#{step} dt", text: I18n.t("zakah.debts.deducted"), count: 1
  end

  test "the debts step asks for personal need or surplus when there is debt" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:vehicle), included: true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:credit_card), included: true)
    create_balance(account: accounts(:vehicle), date: Date.current, balance: 18_000)
    create_balance(account: accounts(:credit_card), date: Date.current, balance: 1000)

    get zakah_path

    message = I18n.t("zakah.gaps.missing_debt_offset", account: accounts(:vehicle).name)
    assert_select "[data-zakah-gaps] li p", text: message, count: 1
    assert_select "[data-zakah-step=debts][open] [data-zakah-gaps]" do
      assert_select "p", text: message
      assert_select "a", count: 0
    end
    assert_select "[data-zakah-step=debts] a[href=?][data-turbo-frame=modal]", edit_zakah_debts_path,
                  text: I18n.t("zakah.debts.open_form"), count: 1
  end

  test "step 3 lists an overdraft as money owed" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    ZakahAccountSetting.create!(user: @user, account: accounts(:depository), included: true)
    create_balance(account: accounts(:depository), date: Date.current, balance: -200)

    get zakah_path

    step = "[data-zakah-step=debts]"
    assert_select "#{step} tbody tr", text: /#{Regexp.escape(accounts(:depository).name)}/, count: 1 do
      assert_select "span", text: I18n.t("zakah.treatments.overdrawn")
      assert_select "span", text: I18n.t("zakah.lines.type_ruling"), count: 0
      assert_select "td", text: "$200.00"
    end
    assert_debt_selection_link
  end

  test "a ticked zero-balance liability already counts as a debt selection" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    loan = accounts(:loan)
    ZakahAccountSetting.create!(user: @user, account: loan, included: true)
    create_balance(account: loan, date: Date.current, balance: 0)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=debts] tbody tr", text: /#{Regexp.escape(loan.name)}/ do
      assert_select "td", text: "$0.00"
    end
    assert_select "[data-zakah-step=debts] p", text: /Tick your debts in your accounts/, count: 0
  end

  test "with no accounts chosen the total links to the assets step" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)

    get zakah_path

    assert_select "[data-zakah-step=total]:not([open])"
    assert_select "[data-zakah-inherited-gaps=total] a[href='#zakah-step-assets']"
  end

  test "an unconfirmed crossing shows today's figures until the user confirms it" do
    enable_zakah_for_walk
    seed_anniversary_example(@user)

    assert_no_difference("ZakahSetting.count") { get zakah_path }

    assert_response :success
    assert_select "[data-zakah-step=total]", text: /\$30,000\.00/
    assert_select "[data-zakah-step=hawl]" do
      assert_select "[data-zakah-hawl=found] dd", text: "26.06.2025"
      assert_select "[data-zakah-hawl=anniversary]",
                    text: "With this start date, your hawl anniversary is 16.06.2026 (1 Muharram 1448 AH)."
      assert_select "form[action=?] button", zakah_hawl_path, text: "Confirm this date"
      assert_select "form[action=?] input[name='zakah_setting[hawl_start_on]'][value='2025-06-26']", zakah_hawl_path
    end
    assert_select "[data-zakah-summary=incomplete]" do
      assert_select "span", text: I18n.t("zakah.summary.status.incomplete")
      assert_select "a[href='#zakah-step-hawl']", text: I18n.t("zakah.summary.review_items", count: 1)
      assert_select "a[href='#zakah-hawl-confirm']"
      assert_select "[data-zakah-summary-net]", text: "$30,000.00"
      assert_select "[data-zakah-valued-on]", text: "Valued on 17.06.2026"
    end

    patch zakah_hawl_path, params: { zakah_setting: { hawl_start_on: "2025-06-26" } }
    follow_redirect!

    assert_equal HAWL_START_ON, @user.reload.zakah_setting.hawl_start_on
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=start] dd", text: "26.06.2025 (1 Muharram 1447 AH)"
    assert_select "[data-zakah-step=hawl] form[action=?]", zakah_hawl_path, count: 0
    assert_select "[data-zakah-summary=due] [data-zakah-headline]", text: "$500.00"
  end

  test "a price gap shows a lower bound and no proposal" do
    enable_zakah_for_walk
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)
    seed_checking_balances(@user, HAWL_TODAY - 10 => 400, HAWL_TODAY - 9 => 1000)
    seed_metal_quotes(HAWL_TODAY - 10, HAWL_TODAY, step: 1, metals: { "XAU" => 100 })
    [ HAWL_TODAY - 9, HAWL_TODAY - 2 ].each { |date| seed_metal_quotes(date, metals: { "XAG" => 1 }) }

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=hawl]" do
      assert_select "[data-zakah-hawl=since_at_least]", text: "Above nisab since at least 15.06.2026."
      assert_select "li p", text: "Your wealth could not be compared with nisab on 14.06.2026."
      assert_select "[data-zakah-hawl=found], [data-zakah-hawl=anniversary]", count: 0
      assert_select "form[action=?]", zakah_hawl_path, count: 0
    end
    assert_select "[data-zakah-step=nisab] li p", text: "Silver price unavailable for this date."
    assert_select "[data-zakah-summary=incomplete] a[href='#zakah-step-nisab']", text: I18n.t("zakah.summary.review_items", count: 2)
  end

  test "reaching the recent window edge shows the history limit" do
    enable_zakah_for_walk
    first = HAWL_TODAY - 1.year
    seed_checking_balances(@user, first - 1 => 1000)
    seed_metal_quotes(first, HAWL_TODAY)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=hawl]" do
      assert_select "[data-zakah-hawl=since_at_least]", text: "Above nisab since at least 17.06.2025."
      assert_select "li p", text: "The history checked starts on 17.06.2025."
      assert_select "[data-zakah-hawl=found], [data-zakah-hawl=anniversary]", count: 0
      assert_select "form[action=?]", zakah_hawl_path, count: 0
    end
    assert_select "[data-zakah-summary=incomplete] p", text: "Above nisab since at least 17.06.2025."
  end

  test "a valued low today describes the current hawl without an amount" do
    enable_zakah_for_walk
    seed_checking_balances(@user, HAWL_TODAY - 2 => 1000, HAWL_TODAY => 594)
    seed_metal_quotes(HAWL_TODAY - 2, HAWL_TODAY)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=below_today]",
                  text: "Your wealth is below nisab today. There is no current hawl start date."
    assert_select "[data-zakah-step=hawl] form[action=?]", zakah_hawl_path, count: 0
    assert_select "[data-zakah-summary=below_nisab] p", text: I18n.t("zakah.result.below_today")
    assert_select "[data-zakah-summary=below_nisab] [data-zakah-headline]", text: I18n.t("zakah.summary.no_zakah_due")
    assert_select "[data-zakah-summary] [data-zakah-valued-on]", count: 0
  end

  test "a saved start keeps resetting until the user confirms the proven restart" do
    start = HAWL_START_ON
    today = start + 5
    enable_zakah_for_walk(today)
    seed_checking_balances(@user, start - 1 => 400, start => 1000, start + 2 => 400, start + 3 => 1200)
    seed_metal_quotes(start - 1, today)
    setting = @user.create_zakah_setting!
    assert setting.confirm_hawl_start(start)
    saved = setting.attributes.slice("hawl_start_on", "hawl_confirmed_at", "updated_at")

    2.times do
      get zakah_path

      assert_response :success
      assert_reset_and_restart
      assert_equal saved, setting.reload.attributes.slice("hawl_start_on", "hawl_confirmed_at", "updated_at")
    end

    patch zakah_hawl_path, params: { zakah_setting: { hawl_start_on: start.iso8601 } }
    follow_redirect!

    assert_reset_and_restart

    patch zakah_hawl_path, params: { zakah_setting: { hawl_start_on: (start + 3).iso8601 } }
    follow_redirect!

    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=reset]", count: 0
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=start] dd", text: /29\.06\.2025/
    assert_select "[data-zakah-summary=hawl_pending] [data-zakah-headline]", text: /19\.06\.2026/
  end

  test "a reset still shows a lower bound when the restart crosses a quote gap" do
    start = HAWL_START_ON
    today = start + 9
    enable_zakah_for_walk(today)
    Zakah::PriceHistory.any_instance.stubs(:import_if_missing).returns(Zakah::PriceHistory::Status.new)
    seed_checking_balances(@user, start - 1 => 400, start => 1000, start + 2 => 400, start + 3 => 1200)
    seed_metal_quotes(start - 1, today, step: 1, metals: { "XAU" => 100 })
    [ start - 1, start, start + 7 ].each { |date| seed_metal_quotes(date, metals: { "XAG" => 1 }) }
    assert @user.create_zakah_setting!.confirm_hawl_start(start)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=reset] p", text: /On 28\.06\.2025, your net wealth was/
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=since_at_least]", text: "Above nisab since at least 03.07.2025."
    assert_select "[data-zakah-step=hawl] form[action=?]", zakah_hawl_path, count: 0
    assert_select "[data-zakah-step=nisab] li p", text: "Silver price unavailable for this date."
    assert_select "[data-zakah-summary=incomplete] p", text: "Above nisab since at least 03.07.2025."
  end

  test "a reset with a valued low today gives the current-hawl below result" do
    start = HAWL_START_ON
    today = start + 2
    enable_zakah_for_walk(today)
    seed_checking_balances(@user, start - 1 => 400, start => 1000, today => 400)
    seed_metal_quotes(start - 1, today)
    assert @user.create_zakah_setting!.confirm_hawl_start(start)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=reset] p", text: /\$400\.00, below the nisab of \$595\.00/
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=below_today]",
                  text: "Your wealth is below nisab today. There is no current hawl start date."
    assert_select "[data-zakah-summary=below_nisab] p", text: I18n.t("zakah.result.below_today")
    assert_select "[data-zakah-summary=below_nisab] p", text: I18n.t("zakah.summary.hawl_reset", date: "28.06.2025")
  end

  test "a completed hawl values wealth and nisab on its anniversary" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    today = Date.new(2026, 6, 17)
    travel_to @user.family.resolved_time_zone.local(2026, 6, 17, 12)
    seed_confirmed_year(today)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=reset]", count: 0
    assert_select "[data-zakah-summary=due] [data-zakah-headline]", text: "$500.00"
    assert_select "[data-zakah-valued-on]", text: "Hawl completed and valued on 06-16-2026 (1 Muharram 1448 AH).", count: 1
    assert_select "[data-zakah-rate]", text: I18n.t("zakah.result.rate_of_net", rate: "2.5%")
    assert_select "p", text: I18n.t("zakah.summary.first_year_only"), count: 0
    assert_select "[data-zakah-summary=due] [data-zakah-explanation=due]" do
      assert_select "[data-zakah-explanation-row=net] dd", text: "$20,000.00"
      assert_select "[data-zakah-explanation-row=due] dd", text: "$20,000.00 × 2.5% = $500.00"
      assert_select "p", text: /06-16-2026 \(1 Muharram 1448 AH\)/
    end
  end

  test "a pending hawl values today and says when the hawl completes" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    today = Date.new(2026, 6, 15)
    travel_to @user.family.resolved_time_zone.local(2026, 6, 15, 12)
    seed_confirmed_year(today)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-step=hawl] [data-zakah-hawl=reset]", count: 0
    assert_select "[data-zakah-step=total]", text: /\$10,000\.00/
    assert_select "[data-zakah-summary=hawl_pending] [data-zakah-headline]", text: /06-16-2026/
    assert_select "[data-zakah-valued-on]", text: "Valued on 06-15-2026", count: 1
    assert_select "[data-zakah-summary=hawl_pending] [data-zakah-headline]", text: /\$/, count: 0
  end

  test "a completed hawl before the recent window still uses historical valuation" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    travel_to @user.family.resolved_time_zone.local(2028, 6, 17, 12)
    sign_in @user
    seed_confirmed_year(Date.new(2026, 6, 17))

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-summary=due] [data-zakah-headline]", text: "$500.00"
    assert_select "[data-zakah-valued-on]", text: "Hawl completed and valued on 06-16-2026 (1 Muharram 1448 AH)."
    assert_select "[data-zakah-summary-net]", text: "$20,000.00"
    assert_select "[data-zakah-summary=due] p", text: I18n.t("zakah.summary.first_year_only"), count: 1
  end

  test "step 5 links to the asset gap when the start date is before an account's history" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    start_on = Date.current - 100
    @user.create_zakah_setting!.confirm_hawl_start(start_on)
    account = accounts(:depository)
    ZakahAccountSetting.create!(user: @user, account: account, included: true)
    create_balance(account: account, date: start_on + 30, balance: 1000)

    get zakah_path

    assert_response :success
    assert_select "[data-zakah-hawl=history] li", text: /#{Regexp.escape(account.name)}/
    assert_select "[data-zakah-step=assets] li p", text: /#{Regexp.escape(account.name)}: its balance history starts on/
    assert_select "[data-zakah-inherited-gaps=hawl] a[href='#zakah-step-assets']"
    assert_select "[data-zakah-hawl=enter_yourself]"
  end

  test "step 5 links to the asset gap for an account with no balance rows" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    @user.create_zakah_setting!.confirm_hawl_start(Date.current - 1)
    account = accounts(:depository)
    ZakahAccountSetting.create!(user: @user, account: account, included: true)

    carry_forward_queries = 0
    count_carry_forward = ->(*, payload) do
      carry_forward_queries += 1 if payload[:sql].match?(/JOIN LATERAL .*ORDER BY "balances"\."date" DESC/m)
    end
    ActiveRecord::Base.uncached do
      ActiveSupport::Notifications.subscribed(count_carry_forward, "sql.active_record") { get zakah_path }
    end

    assert_response :success
    assert_equal 1, carry_forward_queries
    assert_select "[data-zakah-hawl=history]", count: 0
    assert_select "[data-zakah-step=assets] li p", text: I18n.t("zakah.gaps.no_balance_history", account: account.name)
    assert_select "[data-zakah-inherited-gaps=hawl] a[href='#zakah-step-assets']"
    assert_select "[data-zakah-hawl=enter_yourself]", text: I18n.t("zakah.hawl.history.enter_yourself")
  end

  test "starting the hawl on the valuation date only calculates net wealth once" do
    set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
    today = Date.current
    @user.create_zakah_setting!.confirm_hawl_start(today)
    Zakah::NetWealth.any_instance.expects(:on).never
    Zakah::Nisab.any_instance.expects(:on).never

    get zakah_path

    assert_response :success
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
    def assert_debt_selection_link
      assert_select "[data-zakah-step=debts] p", text: "Tick your debts in your accounts to include them in the estimate." do
        assert_select "a.text-link[href=?][data-turbo-frame=modal]", edit_zakah_accounts_path, text: "your accounts"
      end
    end

    def set_preferences(prefs)
      @user.update!(preferences: (@user.preferences || {}).merge(prefs))
    end

    def assert_reset_and_restart
      assert_select "[data-zakah-step=hawl]" do
        assert_select "[data-zakah-hawl=reset] p", text: /Your start date of 26\.06\.2025 no longer counts/
        assert_select "[data-zakah-hawl=found] dd", text: "29.06.2025"
        assert_select "form[action=?] button", zakah_hawl_path, text: "Confirm this date"
        assert_select "[data-zakah-hawl=start]", count: 0
      end
      assert_select "[data-zakah-summary=incomplete] p", text: "Found hawl start 29.06.2025."
      assert_select "[data-zakah-summary=incomplete] a[href='#zakah-hawl-confirm']"
    end

    def enable_zakah_for_walk(today = HAWL_TODAY)
      set_preferences("preview_features_enabled" => true, "zakah_enabled" => true)
      @user.family.update!(date_format: "%d.%m.%Y")
      travel_to_family_day(@user, today)
      sign_in @user
    end

    def seed_confirmed_year(through)
      seed_anniversary_example(@user, through: through)
      assert @user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)
    end
end
