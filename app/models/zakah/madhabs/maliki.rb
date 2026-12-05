# The Maliki school. Its values are Islamweb's, which follows Imam Malik on
# debts; only the sources name the school's view.
class Zakah::Madhabs::Maliki < Zakah::Madhabs::Islamweb
  def worn_jewelry = majority_worn_jewelry

  # Debt is set against surplus non-zakatable assets first.
  def debt_method = ruling(:surplus_first, dar_al_ifta_debts, "en/298531", "en/116828")

  def hawl_break = majority_hawl_break
end
