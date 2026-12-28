# frozen_string_literal: true

# SUCCESSOR_URL hands new visitors to the replacement site while everything
# already issued here keeps working (docs/operations.md).
RSpec.describe 'Successor site redirect', type: :request do
  stash_env 'SUCCESSOR_URL', 'REGISTRATION_ENABLED', clear: true

  let(:successor) { 'https://app.example.com' }
  # The connected apps' API accounts are internal ones.
  let(:account) { create(:account, :internal) }
  let(:author) { create(:user, account:) }
  let(:template) { create(:template, account:, author:, only_field_types: %w[text]) }
  let(:submission) { create(:submission, :with_submitters, template:, created_by_user: author) }

  before do
    create(:user, account: create(:account, :operator))
    ENV['REGISTRATION_ENABLED'] = 'true'
  end

  it 'changes nothing while unset or malformed' do
    [nil, 'http://app.example.com', 'https://app.example.com/path', 'app.example.com'].each do |value|
      ENV['SUCCESSOR_URL'] = value

      get '/'
      expect(response).to have_http_status(:ok)
      expect(Docuseal.registration_enabled?).to be(true)
    end
  end

  context 'when set' do
    before { ENV['SUCCESSOR_URL'] = successor }

    it 'sends signed-out visitors to the new site and closes sign-up' do
      %w[/ /pricing /sign_up].each do |path|
        get path
        expect(response).to have_http_status(:found)
        expect(response.location).to eq(successor)
      end

      expect { post '/sign_up', params: { user: { email: 'new@example.com' } } }.not_to change(User, :count)
      expect(response).to have_http_status(:not_found)
    end

    it 'keeps issued signing links, verification, legal pages and sign-in working' do
      ["/s/#{submission.submitters.first.slug}", '/verify', '/terms', '/privacy', '/sign_in'].each do |path|
        get path
        expect(response).to have_http_status(:ok), path
      end
    end

    it 'keeps the API and signed-in pages working' do
      get '/api/submissions', headers: { 'x-auth-token': author.access_token.token }
      expect(response).to have_http_status(:ok)

      sign_in(author)
      get '/'
      expect(response).not_to redirect_to(successor)

      get '/pricing'
      expect(response).to have_http_status(:ok)
    end
  end
end
