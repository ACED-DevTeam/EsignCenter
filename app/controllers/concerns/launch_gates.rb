# frozen_string_literal: true

module LaunchGates
  extend ActiveSupport::Concern

  # Future registration and billing controllers should use these as before actions.
  private

  # A temporary redirect, so browsers do not remember it if the switch is undone.
  def redirect_to_successor
    redirect_to Docuseal.successor_url, allow_other_host: true if Docuseal.successor_url
  end

  def require_registration_enabled!
    head :not_found unless Docuseal.registration_enabled?
  end

  def require_billing_enabled!
    head :not_found unless Docuseal.billing_enabled?
  end
end
