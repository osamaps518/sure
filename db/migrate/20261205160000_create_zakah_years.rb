class CreateZakahYears < ActiveRecord::Migration[8.1]
  def change
    create_table :zakah_years, id: :uuid do |t|
      # The unique [user_id, anniversary_on] index below covers user_id lookups.
      t.references :user, null: false, type: :uuid, foreign_key: { on_delete: :cascade }, index: false
      t.date :anniversary_on, null: false
      t.decimal :due_amount, precision: 19, scale: 4
      t.string :currency
      t.datetime :paid_at
      t.timestamps
    end
    add_index :zakah_years, [ :user_id, :anniversary_on ], unique: true
  end
end
