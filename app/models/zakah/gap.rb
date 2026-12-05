# One reason an estimate is incomplete. `reason` maps to zakah.gaps.<reason>;
# `subject` (an account, a metal) and `on` (a date) say what and when, if known.
Zakah::Gap = Data.define(:reason, :subject, :on) do
  def initialize(reason:, subject: nil, on: nil)
    super
  end

  def message(date: on&.iso8601)
    account = subject if subject.is_a?(Account)
    metal = I18n.t("zakah.metals.#{subject}") if reason == :missing_metal_quote
    I18n.t("zakah.gaps.#{reason}", account: account&.name, metal: metal, date: date)
  end
end
