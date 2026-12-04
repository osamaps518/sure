# Net zakatable wealth on a date, line by line. The rules live in
# Zakah::Classifier; this class gathers one day's values from a Zakah::Ledger,
# which loads its window in bulk. Pass a ledger covering every date you'll ask
# for (a hawl walk shares one); without one, each call loads its own dates.
class Zakah::NetWealth
  Breakdown = Data.define(:lines, :zakatable_total, :eligible_debt, :surplus_assets,
                          :earned_interest, :interest_owed, :gaps)

  # role: :zakatable, :exempt, :debt or :review.
  # value: the part that counts for its role (zakatable amount, or debt owed);
  # exempt_value: non-zakatable value that can offset debt when tagged surplus;
  # interest: earned (assets) or owed (liabilities), never zakah.
  # ruling_key indexes the madhab's asset rulings (Zakah::Madhabs::Islamweb#assets),
  # or is :debt for a liability.
  Line = Data.define(:account, :role, :ruling_key, :value, :exempt_value, :interest, :debt_offset, :gaps)

  attr_reader :user

  def initialize(user, ledger: nil)
    @user = user
    @ledger = ledger
  end

  def on(date)
    breakdown(ledger_for(date, date), date)
  end

  # One Breakdown per day, days with no data included, for walks over the hawl.
  def between(from, to)
    ledger = ledger_for(from, to)
    (from..to).index_with { |date| breakdown(ledger, date) }
  end

  private
    def ledger_for(from, to)
      @ledger || Zakah::Ledger.new(user, today: to, window_days: (to - from).to_i)
    end

    def breakdown(ledger, date)
      Zakah::Classifier.call(
        accounts: ledger.included_accounts.map { |account| account_input(ledger, account, date) },
        rules: ledger.rules,
        currency: ledger.currency
      )
    end

    def account_input(ledger, account, date)
      setting = ledger.setting_for(account)
      values = ledger.account_values(account, date)

      Zakah::Classifier::AccountInput.new(
        account: account,
        accountable_type: account.accountable_type,
        asset_kind: setting.asset_kind,
        debt_offset: setting.debt_offset,
        total: values.total,
        cash: values.cash,
        interest: values.interest,
        gaps: values.gaps
      )
    end
end
