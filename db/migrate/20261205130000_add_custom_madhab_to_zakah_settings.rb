class AddCustomMadhabToZakahSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :zakah_settings, :custom_madhab_name, :string
    add_column :zakah_settings, :custom_rules, :jsonb, default: {}, null: false
  end
end
