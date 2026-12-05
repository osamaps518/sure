class RemoveFitrPaymentFromZakahSettings < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE zakah_settings
      SET custom_rules = custom_rules - 'fitr_payment'
      WHERE custom_rules ? 'fitr_payment'
    SQL
  end

  # The previous version accepts custom rules without a payment choice.
  def down
  end
end
