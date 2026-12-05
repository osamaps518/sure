class RemoveInterestAmountFromZakahAccountSettings < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :zakah_account_settings,
      "interest_amount >= 0 AND interest_amount <> 'NaN'",
      name: "chk_zakah_account_settings_interest_amount"
    remove_column :zakah_account_settings, :interest_amount, :decimal, precision: 19, scale: 4
  end
end
