# The Shafi'i school. The other rulings are shared (Zakah::Madhabs::Base).
class Zakah::Madhabs::Shafii < Zakah::Madhabs::Base
  def worn_jewelry = majority_worn_jewelry

  # The school's preferred view (al-azhar): debt never blocks zakah.
  def debt_method = ruling(:none, dar_al_ifta_debts)

  def hawl_break = majority_hawl_break

  def fitr_payment = majority_fitr_payment
end
