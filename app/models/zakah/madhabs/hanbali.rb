# The Hanbali school. The other rulings are shared (Zakah::Madhabs::Base).
class Zakah::Madhabs::Hanbali < Zakah::Madhabs::Base
  def worn_jewelry = majority_worn_jewelry

  # Debt is paid first, and zakah is due on the rest: deducted in full.
  def debt_method = ruling(:full, dar_al_ifta_debts)

  def hawl_break = majority_hawl_break

  def fitr_payment = majority_fitr_payment
end
