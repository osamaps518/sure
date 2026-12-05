# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261205140000_make_maliki_the_default_madhab")

class MakeMalikiTheDefaultMadhabMigrationTest < ActiveSupport::TestCase
  setup do
    @followed_islamweb = ZakahSetting.create!(user: users(:family_admin))
    @followed_islamweb.update_column(:madhab, "islamweb")
    @hanafi = ZakahSetting.create!(user: users(:family_member), madhab: "hanafi")
  end

  # The migration changes the column default; drop what the model cached.
  teardown do
    ZakahSetting.reset_column_information
  end

  test "moves settings that followed Islamweb to Maliki and makes Maliki the default" do
    run_migration(:down)
    run_migration(:up)

    assert_equal "maliki", @followed_islamweb.reload.madhab
    assert_equal "hanafi", @hanafi.reload.madhab
    assert_equal "maliki", madhab_default
  end

  test "down puts the Islamweb default back and keeps the rows as they are" do
    run_migration(:up)
    run_migration(:down)

    assert_equal "islamweb", madhab_default
    assert_equal "maliki", @followed_islamweb.reload.madhab
    assert_equal "hanafi", @hanafi.reload.madhab
  end

  private

    def run_migration(direction)
      ActiveRecord::Migration.suppress_messages do
        MakeMalikiTheDefaultMadhab.new.migrate(direction)
      end
    end

    def madhab_default
      ActiveRecord::Base.connection.columns(:zakah_settings).find { |column| column.name == "madhab" }.default
    end
end
