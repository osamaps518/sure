# Records the user's own confirmation that they paid a completed year's zakah.
# Payment status never changes the hawl dates.
class Zakah::PaymentsController < ApplicationController
  include ZakahFeatureGuardable

  def create
    if zakah_year.mark_paid
      redirect_to zakah_path, notice: t(".marked")
    else
      redirect_to zakah_path, alert: t(".unknown_amount")
    end
  end

  def destroy
    zakah_year.undo_payment
    redirect_to zakah_path, notice: t(".undone")
  end

  private
    # Scoped to the signed-in user, so a shared account never reaches another
    # user's years.
    def zakah_year = @zakah_year ||= Current.user.zakah_years.find(params[:year_id])
end
