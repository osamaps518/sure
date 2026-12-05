# The madhabs a user can follow. A ruling's value is one of a closed set of
# options the code reading it implements; a new madhab is a class choosing
# among them plus an entry here:
#   debts[:method]           :surplus_first, :full, :none     (Zakah::Calculator.net)
#   nisab[:basis]            :lower, :gold, :silver
#   hawl[:calendar]          a Zakah::Calendar key, such as :umm_al_qura
#   hawl[:break_below_nisab] :any_day, :at_ends              (Zakah::Hawl#status)
#   hawl[:missing_day]       :last_day_of_month             (Zakah::Calendars::Base#anniversary)
#   hawl[:anniversary_check] :on_anniversary                (Zakah::Hawl#status)
#   assets[key]              :full_balance, :pure_gold_weight, :market_value,
#                            :cash_only, :exempt, :review
# The user's own rules ("custom") aren't registered here: they are built from
# the user's ZakahSetting (Zakah::Madhabs::Custom).
module Zakah::Madhab
  REGISTRY = {
    "islamweb" => "Zakah::Madhabs::Islamweb",
    "hanafi" => "Zakah::Madhabs::Hanafi",
    "maliki" => "Zakah::Madhabs::Maliki",
    "shafii" => "Zakah::Madhabs::Shafii",
    "hanbali" => "Zakah::Madhabs::Hanbali"
  }.freeze

  CUSTOM = "custom".freeze

  def self.keys = REGISTRY.keys
  def self.for(key) = REGISTRY.fetch(key).constantize.new
end
