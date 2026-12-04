# Shared by the zakah tests. Builds zakah state inside each test on existing
# account fixtures: fixtures load globally, so no zakah rows are added to them.
module ZakahTestHelper
  def usd(amount) = Money.new(amount, "USD")

  def zakah_rules = @zakah_rules ||= Zakah::Madhabs::Islamweb.new

  # One account's values as Zakah::Classifier receives them, in USD.
  def account_input(type, total:, cash: nil, interest: 0, asset_kind: nil, debt_offset: nil, gaps: [], name: nil)
    Zakah::Classifier::AccountInput.new(
      account: name || type, accountable_type: type, asset_kind: asset_kind, debt_offset: debt_offset,
      total: total && usd(total), cash: cash && usd(cash), interest: interest && usd(interest), gaps: gaps
    )
  end

  def classify(*accounts)
    Zakah::Classifier.call(accounts: accounts, rules: zakah_rules, currency: "USD")
  end

  def enable_zakah!(user)
    user.update!(preferences: (user.preferences || {}).merge("preview_features_enabled" => true, "zakah_enabled" => true))
  end

  def include_account!(user, account, **attributes)
    ZakahAccountSetting.create!(user: user, account: account, included: true, **attributes)
  end

  def store_rate!(from, to, date, rate)
    ExchangeRate.create!(from_currency: from, to_currency: to, date: date, rate: rate)
  end
end
