# Steps 1–2: which asset accounts are the user's, what each is held for, and
# the interest inside each balance. Writes included, asset_kind and
# interest_amount on asset accounts only; debt_offset belongs to the debts form.
class Zakah::AccountsController < ApplicationController
  include ZakahFeatureGuardable

  COLUMNS = %i[included asset_kind interest_amount].freeze

  def edit
    load_form
  end

  def update
    ZakahAccountSetting.save_answers!(user: Current.user, accounts: accounts, answers: answers, columns: COLUMNS)
    redirect_to zakah_path, notice: t(".saved")
  rescue ActiveRecord::RecordInvalid => e
    load_form
    flash.now[:alert] = e.record.errors.full_messages.to_sentence
    render :edit, status: :unprocessable_entity
  end

  private
    def load_form
      @settings = ZakahAccountSetting.accessible_for(Current.user).where(account_id: accounts.map(&:id)).index_by(&:account_id)
    end

    def accounts
      @accounts ||= Current.user.accessible_accounts.merge(Account.visible).assets.alphabetically.includes(:accountable).to_a
    end

    # accounts[<id>][included|asset_kind|interest_amount], for the ids this
    # form shows only.
    def answers
      permitted = accounts.to_h { |account| [ account.id.to_s, COLUMNS ] }
      params.fetch(:accounts, {}).permit(permitted).to_h
    end
end
