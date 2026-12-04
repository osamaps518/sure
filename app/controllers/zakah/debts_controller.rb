# Step 3: which liabilities are the user's and the interest owed in each, and,
# for the ticked assets that hold non-zakatable value, whether each is a
# personal need or surplus.
#
# Writes included and interest_amount on liability accounts, and debt_offset
# on asset accounts. Never asset_kind, and never included on an asset account.
class Zakah::DebtsController < ApplicationController
  include ZakahFeatureGuardable

  LIABILITY_COLUMNS = %i[included interest_amount].freeze
  OFFSET_COLUMNS = %i[debt_offset].freeze

  def edit
    load_form
  end

  def update
    ZakahAccountSetting.transaction do
      ZakahAccountSetting.save_answers!(user: Current.user, accounts: liabilities,
                                        answers: answers(liabilities, LIABILITY_COLUMNS), columns: LIABILITY_COLUMNS)
      ZakahAccountSetting.save_answers!(user: Current.user, accounts: offset_assets,
                                        answers: answers(offset_assets, OFFSET_COLUMNS), columns: OFFSET_COLUMNS)
    end
    redirect_to zakah_path, notice: t(".saved")
  rescue ActiveRecord::RecordInvalid => e
    load_form
    flash.now[:alert] = e.record.errors.full_messages.to_sentence
    render :edit, status: :unprocessable_entity
  end

  private
    def load_form
      @settings = ZakahAccountSetting.accessible_for(Current.user)
                                     .where(account_id: (liabilities + offset_assets).map(&:id)).index_by(&:account_id)
    end

    def liabilities
      @liabilities ||= Current.user.accessible_accounts.merge(Account.visible).liabilities.alphabetically.to_a
    end

    # Ticked asset accounts that can hold non-zakatable value: Property,
    # Vehicle, OtherAsset, and long-term shares (their holdings' value).
    def offset_assets
      @offset_assets ||= offset_assets_scope.to_a
    end

    def offset_assets_scope
      ticked = ZakahAccountSetting.accessible_for(Current.user).counted
      base = Current.user.accessible_accounts.merge(Account.visible).assets
      # Both sides of #or come from one base: Rails rejects relations that differ in joins or order.
      base.where(id: ticked.select(:account_id), accountable_type: %w[Property Vehicle OtherAsset])
          .or(base.where(id: ticked.where(asset_kind: "long_term_fixed").select(:account_id)))
          .alphabetically
    end

    def answers(accounts, columns)
      permitted = accounts.to_h { |account| [ account.id.to_s, columns ] }
      params.fetch(:accounts, {}).permit(permitted).to_h
    end
end
