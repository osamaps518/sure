# A completed hawl year of one user. A nil due_amount means the estimate was
# incomplete on the anniversary, never that nothing was due.
class ZakahYear < ApplicationRecord
  belongs_to :user

  validates :anniversary_on, presence: true
  validates :currency, presence: true, if: :due_amount

  # Saves the year once per anniversary (race-safe with the unique index).
  # An unpaid year saved without an amount takes one once it is known; a paid
  # year never changes.
  def self.record!(anniversary_on:, due:)
    year = create_or_find_by!(anniversary_on: anniversary_on)
    year.update!(due_amount: due.amount, currency: due.currency.iso_code) if due && year.due.nil? && !year.paid?
    year
  end

  def due = (Money.new(due_amount, currency) if due_amount)

  def paid? = paid_at.present?

  def status
    if paid? then :paid
    elsif due then :due
    else :estimate_incomplete
    end
  end

  # Only a year with a known amount can be marked as paid.
  def mark_paid
    return false if due.nil?

    paid? || update(paid_at: Time.current)
  end

  def undo_payment = update(paid_at: nil)
end
