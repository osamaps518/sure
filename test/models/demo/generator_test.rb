require "test_helper"

class Demo::GeneratorTest < ActiveSupport::TestCase
  setup do
    @family = Family.create!(name: "Demo Family")
    @admin_user = create_user!(@family, "demo-admin@example.com")
  end

  %i[generate_default_data! generate_empty_data! generate_new_user_data!].each do |mode|
    test "#{mode} enables AI and preview features for both demo users without a provider" do
      User.find_by!(email: "user@example.com").update!(email: "existing-user@example.com")
      User.any_instance.stubs(:ai_available?).returns(false)
      generator = Demo::Generator.new(seed: 42)
      %i[create_realistic_categories! create_realistic_accounts! create_realistic_transactions!
         generate_budget_auto_fill! create_sample_rules! generate_goals! create_monitoring_api_key!].each do |step|
        generator.stubs(step)
      end

      generator.public_send(mode, skip_clear: true)

      family = User.find_by!(email: "user@example.com").family
      assert_equal %w[admin member], family.users.order(:role).pluck(:role)
      family.users.each do |user|
        assert user.ai_enabled, "#{user.role} should have AI enabled"
        assert user.show_ai_sidebar?, "#{user.role} should start with the AI sidebar open"
        assert user.preview_features_enabled?, "#{user.role} should have preview access"
      end
      assert_not family.users.find_by!(role: "member").zakah_enabled?
    end
  end

  test "default demo data links the public on-chain wallets without reading a chain" do
    # WebMock refuses any request, so this also proves generation stays offline.
    User.find_by!(email: "user@example.com").update!(email: "existing-user@example.com")
    generator = Demo::Generator.new(seed: 42)
    %i[create_realistic_categories! create_realistic_accounts! create_realistic_transactions!
       generate_budget_auto_fill! create_sample_rules! generate_goals! create_monitoring_api_key!].each do |step|
      generator.stubs(step)
    end

    generator.generate_default_data!(skip_clear: true)

    item = User.find_by!(email: "user@example.com").family.onchain_wallet_item
    expected = Demo::Generator::ONCHAIN_DEMO_WALLETS.map { |wallet| [ wallet[:chain], Onchain::Chains.canonical_address(wallet[:chain], wallet[:address]) ] }
    assert_equal expected.sort, item.wallet_keys.sort
    assert_equal %w[BTC ETH SOL USDC USDC USDT USDT], item.onchain_wallet_accounts.pluck(:symbol).sort
    assert item.onchain_wallet_accounts.all? { |row| row.account&.accountable_type == "Crypto" }
    assert_equal 1, item.syncs.count, "the item sync fills in the real balances"
  end

  test "default demo data stores the food pack's rate for the hawl anniversary offline" do
    User.find_by!(email: "user@example.com").update!(email: "existing-user@example.com")
    generator = Demo::Generator.new(seed: 42)
    %i[create_realistic_categories! create_realistic_accounts! create_realistic_transactions!
       generate_budget_auto_fill! create_sample_rules! generate_goals! create_monitoring_api_key!].each do |step|
      generator.stubs(step)
    end

    generator.generate_default_data!(skip_clear: true)

    user = User.find_by!(email: "user@example.com")
    food = Zakah::FamilyFood.for(Money.new(1_000, user.family.primary_currency_code), on: Zakah::Hawl.new(user).saved_anniversary_on)
    assert_equal 15, food.families
  end

  test "production sample reset includes Wallet in the normal accounts and transactions phases" do
    Rails.stubs(:env).returns(ActiveSupport::EnvironmentInquirer.new("production"))
    generator = Demo::Generator.new(seed: 42)
    stub_non_wallet_activity(generator)
    @family.expects(:sync_later)

    generator.generate_new_user_data_for!(@family, email: @admin_user.email)

    assert_wallet_demo_activity
  end

  test "production default demo includes Wallet in the normal accounts and transactions phases" do
    Rails.stubs(:env).returns(ActiveSupport::EnvironmentInquirer.new("production"))
    generator = Demo::Generator.new(seed: 42)
    generator.stubs(:create_family_and_users!).returns(@family)
    generator.stubs(:create_monitoring_api_key!)
    stub_non_wallet_activity(generator)

    generator.generate_default_data!(skip_clear: true)

    assert_wallet_demo_activity
  end

  test "sample data generates loan payments before its transaction commits" do
    generator = Demo::Generator.new(seed: 42)
    stub_non_loan_activity(generator)
    @family.expects(:sync_later)

    generator.generate_new_user_data_for!(@family, email: @admin_user.email)

    assert_demo_loan_payments
  end

  test "default demo generates loan payments inside a refresh transaction" do
    generator = Demo::Generator.new(seed: 42)
    generator.stubs(:create_family_and_users!).returns(@family)
    generator.stubs(:create_monitoring_api_key!)
    stub_non_loan_activity(generator)

    ActiveRecord::Base.transaction do
      generator.generate_default_data!(skip_clear: true, email: @admin_user.email)
      assert_demo_loan_payments
    end
  end

  test "monitoring api key creation reassigns stale demo monitoring key owned by another user" do
    stale_family = Family.create!(name: "Old Demo Family")
    stale_user = create_user!(stale_family, "old-demo-admin@example.com")
    stale_key = stale_user.api_keys.create!(
      name: "monitoring",
      key: ApiKey::DEMO_MONITORING_KEY,
      scopes: [ "read" ],
      source: "monitoring"
    )

    monitoring_key = Demo::Generator.new.send(:create_monitoring_api_key!, @family)

    assert_equal stale_key.id, monitoring_key.id
    assert_equal @admin_user, monitoring_key.user
    assert_equal "monitoring", monitoring_key.source
    assert_equal [ "read" ], monitoring_key.scopes
    assert_equal 1, ApiKey.where(display_key: ApiKey::DEMO_MONITORING_KEY).count
  end

  test "monitoring api key creation reuses the current admin user's key" do
    existing_key = @admin_user.api_keys.create!(
      name: "monitoring",
      key: ApiKey::DEMO_MONITORING_KEY,
      scopes: [ "read" ],
      source: "monitoring"
    )

    monitoring_key = Demo::Generator.new.send(:create_monitoring_api_key!, @family)

    assert_equal existing_key, monitoring_key
    assert_equal 1, ApiKey.where(display_key: ApiKey::DEMO_MONITORING_KEY).count
  end

  test "sample rules come in groups and are all switched off" do
    generator = Demo::Generator.new(seed: 42)
    generator.send(:create_realistic_categories!, @family)
    existing_rule_ids = @family.rules.ids
    generator.send(:create_sample_rules!, @family)

    rules = @family.rules.where.not(id: existing_rule_ids).ordered.includes(:rule_group, :conditions, :actions).to_a
    assert_equal 5, rules.size
    assert rules.none?(&:active?), "sample rules must stay off until someone switches them on"
    assert_equal [ "Groceries", "Subscriptions" ], @family.rule_groups.order(:name).pluck(:name)
    assert rules.any? { |rule| rule.rule_group.nil? }, "the demo should also show a rule without a group"

    netflix = rules.find { |rule| rule.conditions.first.value == "Netflix" }
    assert_equal "Subscriptions", netflix.rule_group.name
    assert_equal @family.categories.find_by!(name: "Entertainment").id, netflix.actions.first.value

    # Each group's rules sit directly below it, in the order the page shows.
    assert_equal @family.rules.ordered.to_a, Rule::Layout.new(@family).items.flat_map { |item| item.group? ? item.rules : [ item.rule ] }
  end

  # Regression for a `rake demo_data:default` crash: the goal-seeding matrix
  # linked several active goals to the same account as a 100%-whole-account
  # claim each, which violates GoalAccount#whole_account_link_must_be_exclusive
  # the moment the second one tries to save.
  test "generate_goals! seeds the full matrix without raising" do
    @family.update!(currency: "USD")
    @family.accounts.create!(accountable: Depository.new, name: "Primary Checking",
                              currency: @family.currency, balance: 150_000)
    @family.accounts.create!(accountable: Depository.new, name: "Secondary Savings",
                              currency: @family.currency, balance: 10_000)

    assert_difference "@family.goals.count", 9 do
      Demo::Generator.new.send(:generate_goals!, @family)
    end
  end

  # The demo's transfers are recorded ones, not auto-match suggestions. The
  # investment card counts only a confirmed transfer's leg as a flow, so
  # left pending, the quarterly HSA contributions showed as none.
  test "demo transfers are confirmed and count as the HSA's contributions" do
    @family.update!(currency: "USD")
    generator = Demo::Generator.new(seed: 42)
    generator.send(:create_realistic_categories!, @family)
    generator.send(:create_realistic_accounts!, @family)
    generator.send(:generate_additional_savings_transfers!)

    hsa = @family.accounts.find_by!(name: "Fidelity HSA Investment")
    deposits = hsa.entries.where(name: "HSA Contribution")
    assert deposits.any?, "the demo must record HSA contributions, or this asserts nothing"
    assert_equal [ "confirmed" ], Transfer.joins(inflow_transaction: :entry).where(entries: { account_id: hsa.id }).distinct.pluck(:status)

    totals = InvestmentStatement::Totals.new(@family, account_ids: [ hsa.id ], date_range: deposits.minimum(:date)..Date.current).call
    assert_equal(-deposits.sum(:amount), totals[:contributions])
  end

  # The demo family's loans were bare Loan.new records -- no rate, no term, and
  # the mortgage's principal a transaction rather than an opening valuation --
  # so none of them had a schedule to show. The mortgage is adjustable with
  # recorded changes, so the demo shows a schedule re-amortising; the other two
  # are fixed.
  test "demo loans carry the terms and principal a schedule is built from" do
    @family.update!(currency: "USD")
    generator = Demo::Generator.new(seed: 42)
    generator.send(:create_realistic_categories!, @family)
    generator.send(:create_realistic_accounts!, @family)
    generator.send(:generate_major_purchases!)

    mortgage = @family.accounts.find_by!(name: "Home Mortgage").loan
    assert mortgage.variable_rate_type?, "the demo mortgage should be adjustable"
    assert_equal BigDecimal("320000"), mortgage.original_balance.amount
    assert_equal mortgage.start_date, mortgage.origination_date
    assert mortgage.amortization_schedule.re_amortising?,
      "a recorded rate change must move the demo mortgage's repayment"

    # The leverage card reads the loan's down payment; the cash-flow history
    # records the deposit as a transaction. The two must be the same figure.
    checking = generator.instance_variable_get(:@chase_checking)
    deposit = checking.entries.find_by!(name: "Home Down Payment")
    assert_equal deposit.amount, mortgage.down_payment,
      "the mortgage's down payment must match the deposit the demo records"

    [ "Car Loan", "Student Loan" ].each do |name|
      loan = @family.accounts.find_by!(name: name).loan
      assert_not loan.variable_rate_type?, "#{name} should be fixed"
      assert loan.amortization_schedule&.payments&.any?, "#{name} should have a schedule"
    end
  end

  # Owner review of #3474: the demo loans' figures must add up. Each loan pays
  # its own schedule's principal and interest and nothing else moves its
  # balance, so today it owes what its schedule says -- except the student
  # loan, which made one extra payment (2,000, a year ago) and so is ahead of
  # its schedule for a real reason.
  test "demo loans owe what their own schedules say, the student loan ahead by its extra payment" do
    @family.update!(currency: "USD")
    generator = Demo::Generator.new(seed: 42)
    generator.send(:create_realistic_categories!, @family)
    generator.send(:create_realistic_accounts!, @family)
    generator.send(:generate_housing_transactions!)
    generator.send(:generate_transportation_transactions!)
    generator.send(:generate_major_purchases!)
    generator.send(:generate_loan_payments!)
    checking = generator.instance_variable_get(:@chase_checking)
    today = Date.current

    { "Home Mortgage" => 0, "Car Loan" => 0, "Student Loan" => 2_000 }.each do |name, extra|
      account = @family.accounts.find_by!(name: name)
      Sync.create!(syncable: account).perform
      due = account.reload.loan.amortization_schedule.payments.select { |payment| payment.date <= today }
      assert due.any?, "#{name} must have payments due, or this asserts nothing"
      assert_in_delta due.last.ending_balance.amount - extra, account.balance, 0.01,
        "#{name} must owe its schedule's balance today#{" less its extra payment" if extra.positive?}"
    end

    student = @family.accounts.find_by!(name: "Student Loan").loan
    due = student.amortization_schedule.payments.select { |payment| payment.date <= today }
    booked_interest = checking.entries.where(name: "Student Loan Payment Interest").sum(:amount)
    assert_in_delta due.sum { |payment| payment.interest.amount }, booked_interest, 0.01,
      "the interest booked must be the schedule's interest, not a flat figure"
  end

  # What the chart says about the demo loans follows
  # from their balances. The mortgage and the car loan sit on their schedules,
  # so each pays off on time; the student loan is ahead by its extra payment,
  # so it pays off early. None of them is quoted early while it is not ahead.
  test "demo loans project payoffs that match their balances" do
    @family.update!(currency: "USD")
    generator = Demo::Generator.new(seed: 42)
    generator.send(:create_realistic_categories!, @family)
    generator.send(:create_realistic_accounts!, @family)
    generator.send(:generate_housing_transactions!)
    generator.send(:generate_transportation_transactions!)
    generator.send(:generate_major_purchases!)
    generator.send(:generate_loan_payments!)
    today = Date.current

    projections = [ "Home Mortgage", "Car Loan", "Student Loan" ].to_h do |name|
      account = @family.accounts.find_by!(name: name)
      Sync.create!(syncable: account).perform
      [ name, account.reload.loan.payoff_projection(as_of: today) ]
    end

    [ "Home Mortgage", "Car Loan" ].each do |name|
      assert projections[name].converged?, "#{name} is on schedule, so its projection must clear the balance"
      assert_equal 0, projections[name].months_saved, "#{name} is on schedule, so it must pay off on time"
    end
    assert projections["Student Loan"].converged?, "the student loan's projection must clear the balance"
    assert_operator projections["Student Loan"].months_saved, :>, 0,
      "the extra payment must bring the student loan's payoff forward"
  end

  test "default demo turns on Zakah for the admin with a complete hawl and answered accounts" do
    @family.update!(currency: "USD")
    generator = Demo::Generator.new(seed: 42)
    generator.send(:create_realistic_accounts!, @family)
    generator.send(:create_zakah_settings!, @family)
    generator.send(:create_zakah_settings!, @family)

    @admin_user.reload
    assert @admin_user.zakah_enabled?
    setting = @admin_user.zakah_setting
    assert_equal "islamweb", setting.madhab
    assert setting.hawl_confirmed_at
    assert_operator setting.hawl_start_on, :<, 354.days.ago.to_date, "the demo hawl must be complete"

    answers = ZakahAccountSetting.accessible_for(@admin_user).includes(:account).index_by { |row| row.account.name }
    counted = answers.values.select(&:included).map { |row| row.account.name }
    assert_includes counted, "Chase Premier Checking"
    assert_includes counted, "Deutsche Bank EUR Account"
    assert_includes counted, "Marcus High-Yield Savings"
    assert @admin_user.accessible_accounts.exists?(name: "Nancy's Apple Cash")
    assert_not_includes counted, "Nancy's Apple Cash"
    assert_equal "trading", answers["Charles Schwab Brokerage"].asset_kind
    assert_equal "mutual_fund", answers["Vanguard UK ISA"].asset_kind
    assert answers["Primary Residence"].included
    assert_equal "not_for_resale", answers["Primary Residence"].asset_kind
    assert_equal "personal_need", answers["Primary Residence"].debt_offset
    assert answers["2016 Honda Accord"].included
    assert_equal "personal_need", answers["2016 Honda Accord"].debt_offset
    assert answers["2021 Tesla Model 3"].included
    assert_equal "surplus", answers["2021 Tesla Model 3"].debt_offset
    assert answers["Car Loan"].included
    vanguard = @family.accounts.find_by!(name: "Vanguard 401(k)")
    assert_equal "401(k)", vanguard.short_subtype_label
    [ "Vanguard 401(k)", "Fidelity Roth IRA", "Fidelity HSA Investment" ].each do |name|
      assert_nil answers[name], "#{name} should start unselected"
    end
    ZakahAccountSetting.create!(user: @admin_user, account: vanguard, included: true)
    line = Zakah::NetWealth.new(@admin_user).on(Date.current).lines.find { |row| row.account == vanguard }
    assert_includes line.gaps.map(&:reason), :needs_review
  end

  test "Zakah demo families materialize balances for all nine scenarios and preserve existing rows" do
    travel_to Time.utc(2026, 12, 5, 17)
    today = Date.current
    quote = ExchangeRate.create!(from_currency: "XAG", to_currency: "USD", date: today, rate: 34)
    generator = Demo::Generator.new(seed: 42)
    generator.generate_zakah_scenarios!

    equality_user = zakah_demo_user("at-nisab")
    equality_hawl, equality_net, equality_result = zakah_estimate(equality_user, today)
    anniversary = equality_hawl.anniversary_on
    assert_operator anniversary, :<, today, "the existing fractional-cent quote requires an earlier anniversary"
    assert_equal :due, equality_result.status
    assert_equal BigDecimal("654.50"), equality_hawl.valuation_nisab.threshold.amount
    assert_equal equality_hawl.valuation_nisab.threshold, equality_net.net.amount
    assert_equal BigDecimal("16.36"), equality_result.due.amount
    assert_equal equality_net.net.amount.amount, equality_user.family.accounts.sole.balances.find_by!(date: anniversary).end_balance

    below_user = zakah_demo_user("one-cent-below")
    below_hawl, _, below_result = zakah_estimate(below_user, today)
    assert_equal :below_nisab, below_result.status
    assert_nil below_result.due
    assert_equal anniversary, below_hawl.reset.on
    assert_equal equality_net.net.amount.amount - BigDecimal("0.01"), below_hawl.reset.net.amount
    assert below_hawl.below_nisab_today

    _, debt_net, debt_result = zakah_estimate(zakah_demo_user("debts-exceed-assets"), today)
    assert_equal :below_nisab, debt_result.status
    assert_equal 1_500, debt_net.deductible.amount.amount
    assert debt_net.net.amount.zero?

    composition, composition_net, composition_result = zakah_estimate(zakah_demo_user("debt-composition"), today)
    breakdown = composition.valuation_breakdown
    assert_equal 20_000, breakdown.zakatable_total.amount
    assert_equal 12_000, breakdown.eligible_debt.amount
    assert_equal [ "Surplus car" ], breakdown.surplus_lines.map { |line| line.account.name }
    assert_equal [ 500 ], breakdown.owed_lines.select { |line| line.treatment == :overdrawn }.map { |line| line.value.amount }
    assert_equal 8_000, composition_net.surplus_applied.amount.amount
    assert_equal 4_000, composition_net.deductible.amount.amount
    assert_equal 16_000, composition_net.net.amount.amount
    assert_equal :due, composition_result.status
    assert_equal 400, composition_result.due.amount

    pending_hawl, _, pending_result = zakah_estimate(zakah_demo_user("pending"), today)
    assert_equal :hawl_pending, pending_result.status
    assert_equal today - 30, pending_hawl.confirmed_start_on
    assert_operator pending_result.anniversary_on, :>, today
    assert_nil pending_result.due

    older_user = zakah_demo_user("day-30")
    older_hawl, older_net, older_result = zakah_estimate(older_user, today)
    assert_equal :due, older_result.status
    assert_equal Date.new(2025, 3, 29), older_result.anniversary_on
    assert_equal 30, older_hawl.confirmed_start_hijri.day
    assert_equal 29, older_hawl.anniversary_hijri.day
    assert_equal 20_000, older_net.net.amount.amount
    assert_equal 25_000, older_user.family.accounts.sole.reload.balance
    assert_equal Date.new(2024, 4, 9), older_hawl.start_breakdown.lines.sole.history_starts_on
    assert_equal Date.new(2024, 4, 9), Zakah::Nisab.new(older_user).on(Date.new(2024, 4, 9)).silver_quote_on

    later_hawl, later_net, later_result = zakah_estimate(zakah_demo_user("account-opened-later"), today)
    later_history = Zakah::Hawl.history_check(later_hawl.start_breakdown, on: later_hawl.confirmed_start_on)
    assert_equal [ [ "Later checking", today - 180 ] ], later_history.accounts.map { |account, date| [ account.name, date ] }
    assert_empty later_history.gaps
    assert_equal :due, later_result.status
    assert_equal 22_000, later_net.net.amount.amount

    reset_hawl, _, reset_result = zakah_estimate(zakah_demo_user("confirmed-start-resets"), today)
    assert_equal :incomplete, reset_result.status
    assert_equal today - 60, reset_hawl.reset.on
    assert_equal today - 30, reset_hawl.found_start_on
    assert_nil reset_hawl.confirmed_start_on

    found_user = zakah_demo_user("found-start")
    found_hawl, _, found_result = zakah_estimate(found_user, today)
    assert_equal today - 30, found_hawl.found_start_on
    assert_equal :incomplete, found_result.status
    assert_equal [ :hawl_start_unconfirmed ], found_result.gaps.map(&:reason)
    assert found_user.zakah_setting.confirm_hawl_start(found_hawl.found_start_on)
    assert_equal :hawl_pending, zakah_estimate(found_user.reload, today).last.status

    [ equality_result, composition_result, older_result, later_result ].each do |result|
      assert Zakah::FamilyFood.for(result.due, on: result.anniversary_on), "a due scenario shows the families estimate"
    end

    assert equality_user.preview_features_enabled?
    assert equality_user.zakah_enabled?
    assert_not equality_user.family.users.find_by!(role: "member").zakah_enabled?
    assert_no_difference [ "User.count", "Family.count", "ExchangeRate.count" ] do
      generator.generate_zakah_scenarios!
    end
    assert_equal 34, quote.reload.rate
    assert User.exists?(@admin_user.id)
    assert_equal :hawl_pending, zakah_estimate(found_user.reload, today).last.status
  end

  test "Zakah scenario email conflicts leave existing users and rates alone" do
    conflict = create_user!(@family, "partner_zakah-found-start@example.com")
    assert_no_difference [ "Family.count", "User.count", "ExchangeRate.count" ] do
      error = assert_raises(RuntimeError) do
        Demo::Generator.new.generate_zakah_scenarios!
      end
      assert_includes error.message, conflict.email
    end
  end

  test "Zakah scenario rolls back its family and logins when balance sync fails" do
    generator = Demo::Generator.new(seed: 42)
    generator.expects(:sync_family_accounts!).raises(Sync::Error, "balance sync failed")

    assert_raises(Sync::Error) { generator.generate_zakah_scenarios! }
    assert_not Family.exists?(name: "Zakah: At nisab")
    assert_not User.exists?(email: "zakah-at-nisab@example.com")
    assert_not User.exists?(email: "partner_zakah-at-nisab@example.com")
  end

  private
    def zakah_demo_user(slug)
      User.find_by!(email: "zakah-#{slug}@example.com")
    end

    def zakah_estimate(user, today)
      wealth = Zakah::NetWealth.new(user)
      hawl = Zakah::Hawl.new(user, net_wealth: wealth).status(today)
      net = Zakah::Calculator.net(hawl.valuation_breakdown, rules: wealth.rules)
      comparison = Zakah::Calculator.compare(net: net.net, nisab: hawl.valuation_nisab)
      result = Zakah::Calculator.result(hawl: hawl, comparison: comparison, net: net.net, rules: wealth.rules)
      [ hawl, net, result ]
    end

    # Keep the actual loan terms, opening valuations and payment generation in
    # the public orchestration. Unrelated history and provider syncs are omitted
    # so this regression tests the transaction boundary without external calls.
    def stub_non_loan_activity(generator)
      %i[load_securities! generate_salary_history! generate_housing_transactions!
         generate_food_transactions! generate_transportation_transactions!
         generate_entertainment_transactions! generate_shopping_transactions!
         generate_healthcare_transactions! generate_travel_transactions!
         generate_personal_care_transactions! generate_investment_transactions!
         generate_transfers_and_payments! generate_regular_expenses!
         generate_legacy_transactions! generate_crypto_and_misc_assets!
         generate_budget_auto_fill! generate_goals! sync_family_accounts!].each do |step|
        generator.stubs(step)
      end
      Demo::FinancekitGenerator.any_instance.stubs(:create_accounts!)
      Demo::FinancekitGenerator.any_instance.stubs(:create_transactions!)
    end

    def assert_demo_loan_payments
      {
        "Home Mortgage" => "Mortgage Payment",
        "Student Loan" => "Student Loan Payment",
        "Car Loan" => "Auto Loan Payment"
      }.each do |name, memo|
        account = @family.accounts.find_by!(name: name)
        due = account.loan.amortization_schedule.payments.select { |payment| payment.date <= Date.current }
        assert due.any?, "#{name} should have payments due"
        payments = account.entries.transactions.where(name: memo)
        assert_equal due.size, payments.count, "#{name} should record every scheduled payment"
        assert_equal(-due.sum { |payment| payment.principal.amount }, payments.sum(:amount))
      end
    end

    # Exercise the actual account/transaction orchestration without generating
    # years of unrelated spending, securities, budgets and goals in each test.
    def stub_non_wallet_activity(generator)
      %i[load_securities! generate_salary_history! generate_housing_transactions!
         generate_food_transactions! generate_transportation_transactions!
         generate_entertainment_transactions! generate_shopping_transactions!
         generate_healthcare_transactions! generate_travel_transactions!
         generate_personal_care_transactions! generate_investment_transactions!
         generate_major_purchases! generate_transfers_and_payments! generate_loan_payments!
         generate_regular_expenses! generate_legacy_transactions! generate_crypto_and_misc_assets!
         generate_budget_auto_fill! generate_goals! sync_family_accounts!].each do |step|
        generator.stubs(step)
      end
    end

    def assert_wallet_demo_activity
      item = @family.financekit_items.find_by!(enrollment_id: Demo::FinancekitGenerator::ENROLLMENT_ID)
      assert_equal [ "Apple Card", "Apple Cash", "Nancy's Apple Cash" ], item.accounts.order(:name).pluck(:name)
      assert item.accounts.all?(&:linked?)
      assert item.accounts.all? { |account| account.entries.exists? }
      assert item.last_imported_at
      card = item.accounts.find_by!(name: "Apple Card")
      checking = @family.accounts.find_by!(name: "Chase Premier Checking")
      assert_equal checking, card.entries.find_by!(name: "Apple Card Payment").entryable.transfer.from_account
      assert item.accounts.find_by!(name: "Apple Cash").entries.exists?(name: "Apple Card Daily Cash")
      assert item.accounts.find_by!(name: "Nancy's Apple Cash").entries.exists?(name: "Movie Theater")
      assert_not @family.accounts.exists?(name: "Wallet Demo Checking")
    end

    def create_user!(family, email)
      family.users.create!(
        first_name: "Demo",
        last_name: "Admin",
        email: email,
        password: "password123",
        role: :admin,
        onboarded_at: Time.current,
        ai_enabled: true,
        show_sidebar: true,
        show_ai_sidebar: true,
        ui_layout: :dashboard
      )
    end
end
