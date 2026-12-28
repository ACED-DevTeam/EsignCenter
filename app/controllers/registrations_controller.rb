# frozen_string_literal: true

# Self-serve sign-up by email and password (docs/signup.md). Only `new`,
# `create` and the check-your-email page exist — edit/update/destroy are not
# routed. Every create runs the abuse guards in order — the per-IP attempt
# ceiling, then Turnstile, then the form's own checks (the disposable-address
# blocklist among them), then the per-IP sign-up budget — before anything is
# written, saves the account, its admin and the person's agreement to the
# Terms and the Privacy Policy in one transaction, and never
# signs the user in: Devise mails a confirmation link and the person signs in
# after opening it. The two per-IP limits are different things and the order
# is the point of both: the budget counts sign-ups and is spent only once the
# CAPTCHA and the validation have passed, so five typos from one office never
# lock the office out; the ceiling counts attempts and is spent first,
# because everything after it — the Cloudflare call above all — costs the
# server real work that an anonymous stranger must not be able to order in
# bulk.
class RegistrationsController < Devise::RegistrationsController
  include LaunchGates
  include TurnstileProtected

  before_action :redirect_to_successor, only: %i[new]
  before_action :require_registration_enabled!
  # The sign-up form is the only page in this controller that carries the
  # widget, so it is the only one whose policy is widened; the rule itself
  # (GET only, after set_csp) lives in TurnstileProtected.
  protect_with_turnstile only: %i[new]

  around_action :with_browser_locale

  # For the marketing page at /admin: opening this page is counted as "opened
  # the sign-up page" (what a click on "Start free" leads to), and a sign-up
  # that goes through is counted against the campaign tag of the link the
  # person arrived by. Counters only — the tag rides in a hidden field, not a
  # cookie, and is never stored on the account (MarketingAdmin::Traffic). The
  # page the click came from is kept only when it is one of the public pages:
  # an invitation link's address is never stored.
  include MarketingPageViews

  after_action :count_marketing_signup_open, only: %i[new]

  def new
    build_signup

    @signup_origin = MarketingAdmin::Traffic.signup_token_for(request)

    render :new
  end

  def create
    build_signup(sign_up_params)

    # Read with the same rules as an address, so the form re-rendered after a
    # refusal carries a clean value forward, never what was posted. Neither
    # this nor the tally below can raise or wait: nobody's sign-up depends on
    # a marketing counter (MarketingAdmin::Traffic).
    @signup_origin = MarketingAdmin::Traffic.clean_signup_token(params[:signup_origin])

    return refuse(:too_many_requests) unless ip_attempt_allowed?
    return refuse(:unprocessable_content) unless turnstile_verified?
    return refuse(:unprocessable_content) unless @user.valid?(:registration)
    return refuse(:unprocessable_content) unless legal_versions_current?
    return refuse(:too_many_requests) unless ip_allowed?

    # The confirmation mail goes out from Devise's after_commit, through the
    # platform mail server (devise_mail override).
    if Registrations.save_signup(@user, request:, source: LegalAcceptance::SIGNUP_EMAIL,
                                        versions: legal_versions)
      session[:signup_email] = @user.email
      MarketingAdmin::Traffic.record_signup(@signup_origin, request.user_agent)

      redirect_to after_inactive_sign_up_path_for(@user), status: :see_other
    else
      refuse(:unprocessable_content)
    end
  end

  # "Check your email": what was sent and where. The address is kept for
  # this one page only; the copy still reads right without it (a reload).
  def confirm
    @signup_email = session.delete(:signup_email)
  end

  private

  def build_signup(attrs = {})
    @name = attrs[:name].to_s
    @user = Registrations.build_signup(name: @name, email: attrs[:email], password: attrs[:password],
                                       timezone: attrs[:timezone])

    self.resource = @user
  end

  def refuse(status)
    clean_up_passwords(@user)

    render :new, status:
  end

  def ip_allowed?
    Registrations.assert_ip_allowed!(request.remote_ip)

    true
  rescue RateLimit::LimitApproached
    over_limit

    false
  end

  # The attempt ceiling, checked before the Cloudflare round-trip so that a
  # refused network costs us nothing but a render: the whole point of it is
  # that no stranger can make us hold a web thread on an outbound call they
  # can replay for free. Deliberately not merged with the budget above — that
  # one counts sign-ups and is spent only on success, this one counts tries.
  def ip_attempt_allowed?
    Registrations.assert_ip_attempt_allowed!(request.remote_ip)

    true
  rescue RateLimit::LimitApproached
    over_limit

    false
  end

  # Both per-network refusals say the same thing to the visitor: they are one
  # network being asked to come back later, and which counter ran out is our
  # business, not theirs.
  def over_limit
    @user.errors.add(:base, I18n.t('too_many_sign_ups_from_this_network'))
  end

  # The version of each legal document the form was DISPLAYING, sent back in a
  # hidden field. Checked before anything is written, so somebody who had the
  # page open across a wording change is asked to read the new one rather than
  # being recorded as having agreed to it (LegalDocuments::StaleVersionError).
  # A body with no versions in it at all is stale too: an old client must not
  # be able to skip the check by staying silent.
  def legal_versions
    LegalDocuments.submitted_versions(params)
  end

  def legal_versions_current?
    return true if LegalDocuments.current_versions?(legal_versions)

    @user.errors.add(:base, I18n.t('legal_documents_updated_please_review'))

    false
  end

  # TurnstileProtected#turnstile_passed? says yes or no; the sentence the
  # visitor reads is this form's business.
  def turnstile_verified?
    return true if turnstile_passed?

    @user.errors.add(:base, I18n.t('please_complete_the_verification'))

    false
  end

  def sign_up_params
    return {} unless params[:user].respond_to?(:permit)

    params.require(:user).permit(:name, :email, :password, :timezone)
  end

  def after_inactive_sign_up_path_for(_resource)
    confirm_registration_path
  end
end
