class Zakah::CalculationsController < ApplicationController
  include ZakahFeatureGuardable

  # Reads stored prices only: the page behind the dialog has already queued
  # any missing price history.
  def show
    @statement = Zakah::Statement.new(Current.user)
  end
end
