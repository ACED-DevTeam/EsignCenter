# frozen_string_literal: true

# The public pricing, trust and sub-processor pages (Session 9). Anyone may read them — no
# login and no first-run setup redirect, like VerifyController — and they say
# nothing about the visitor: the pricing table is rendered from
# lib/pricing_matrix.rb, so what we sell is whatever the code enforces.
# The signed-out landing page is DashboardController#maybe_render_landing,
# rendered in the same layout.
class MarketingController < ApplicationController
  include LaunchGates

  layout 'marketing'

  skip_before_action :maybe_redirect_to_setup
  skip_before_action :authenticate_user!
  skip_authorization_check

  before_action :redirect_to_successor, only: %i[pricing]

  around_action :with_english

  include MarketingPageViews

  count_marketing_page_views

  def pricing; end

  def trust; end

  def subprocessors; end
end
