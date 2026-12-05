# Islamweb is a fatwa site, not a madhab, so it is no longer offered. Maliki
# holds the same rulings Islamweb's profile did, so a user who followed it
# moves to Maliki and sees the same figures.
class MakeMalikiTheDefaultMadhab < ActiveRecord::Migration[8.1]
  def up
    change_column_default :zakah_settings, :madhab, from: "islamweb", to: "maliki"
    execute <<~SQL
      UPDATE zakah_settings
      SET madhab = 'maliki'
      WHERE madhab = 'islamweb'
    SQL
  end

  # Maliki stays valid when Islamweb comes back, and nothing records who
  # followed Islamweb, so the rows keep Maliki.
  def down
    change_column_default :zakah_settings, :madhab, from: "maliki", to: "islamweb"
  end
end
