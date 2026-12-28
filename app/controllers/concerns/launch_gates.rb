# frozen_string_literal: true

module LaunchGates
  extend ActiveSupport::Concern

  # Future registration and billing controllers should use these as before actions.
  private

  # Signed-out visitors only. A temporary redirect, so browsers do not remember it if the switch is undone.
  def redirect_to_successor
    return if signed_in? || Docuseal.successor_url.nil?

    redirect_to Docuseal.successor_url, allow_other_host: true
  end

  def require_registration_enabled!
    head :not_found unless Docuseal.registration_enabled?
  end

  def require_billing_enabled!
    head :not_found unless Docuseal.billing_enabled?
  end
end
