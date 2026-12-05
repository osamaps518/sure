# The Maliki school, the default. The other rulings are shared
# (Zakah::Madhabs::Base).
class Zakah::Madhabs::Maliki < Zakah::Madhabs::Base
  def worn_jewelry = majority_worn_jewelry

  # Debt is set against surplus non-zakatable assets first, never against personal need.
  def debt_method = ruling(:surplus_first, dar_al_ifta_debts, "en/298531", "en/116828")

  def hawl_break = majority_hawl_break

  def fitr_payment = majority_fitr_payment
end
