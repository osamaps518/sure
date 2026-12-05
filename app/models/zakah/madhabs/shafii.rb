# The Shafi'i school. Everything else follows Islamweb.
class Zakah::Madhabs::Shafii < Zakah::Madhabs::Islamweb
  def worn_jewelry = majority_worn_jewelry

  # The school's preferred view (al-azhar): debt never blocks zakah.
  def debt_method = ruling(:none, dar_al_ifta_debts)

  def hawl_break = majority_hawl_break
end
