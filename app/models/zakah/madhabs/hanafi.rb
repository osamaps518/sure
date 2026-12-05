# The Hanafi school. The other rulings are shared (Zakah::Madhabs::Base).
class Zakah::Madhabs::Hanafi < Zakah::Madhabs::Base
  # Worn jewelry is zakatable. It counts at the account's value, because the
  # app can't take gold by weight yet.
  def worn_jewelry = ruling(:market_value, "en/82925")

  # Debt owed to people blocks zakah on the wealth it covers: deducted in full.
  def debt_method = ruling(:full, dar_al_ifta_debts)

  # Nisab is needed only at the start and the end of the hawl. A dip below it
  # in between doesn't break the hawl; losing all the wealth does.
  def hawl_break = ruling(:at_ends, islamic_portal_hawl, islamonline_hawl)

  # Zakat al-Fitr may be paid as its cash value.
  def fitr_payment = ruling(:cash_allowed, "ar/71201")
end
