require 'rake'
require 'rails_helper'

RSpec.describe Rake::Task do
  describe 'instance:bootstrap_admin' do
    subject(:task) { described_class['instance:bootstrap_admin'] }

    let(:email) { 'admin@example.com' }
    let(:password) { 'Senha-de-teste-1' }

    before do
      task.reenable
      Redis::Alfred.set(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING, true)
    end

    after { Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING) }

    def run(admin_email: email, admin_password: password)
      with_modified_env BOOTSTRAP_ADMIN_EMAIL: admin_email, BOOTSTRAP_ADMIN_PASSWORD: admin_password do
        task.invoke
      end
    end

    def onboarding_flag
      Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
    end

    context 'when there is no super admin' do
      it 'creates a confirmed super admin who administers a new account' do
        expect { run }.to change(Account, :count).by(1).and change(SuperAdmin, :count).by(1)

        admin = SuperAdmin.find_by!(email: email)
        expect(admin).to be_confirmed
        expect(admin.valid_password?(password)).to be true
        expect(admin.account_users.first).to be_administrator
      end

      it 'closes the public onboarding' do
        run

        expect(onboarding_flag).to be_nil
      end

      it 'creates the admin even without the onboarding flag' do
        Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)

        expect { run }.to change(SuperAdmin, :count).by(1)
      end
    end

    context 'when a super admin already exists' do
      before { create(:super_admin) }

      it 'creates nothing and closes the public onboarding' do
        expect { run }.to not_change(User, :count).and not_change(Account, :count)

        expect(onboarding_flag).to be_nil
      end

      it 'does not require the credentials' do
        expect { run(admin_email: nil, admin_password: nil) }.not_to raise_error
      end
    end

    context 'when the credentials cannot be used' do
      it 'fails when the email is missing' do
        expect { run(admin_email: nil) }.to raise_error(RuntimeError, /BOOTSTRAP_ADMIN_EMAIL/)
      end

      it 'fails when the password is blank' do
        expect { run(admin_password: '') }.to raise_error(RuntimeError, /BOOTSTRAP_ADMIN_PASSWORD/)
      end

      it 'fails on a weak password without leaking it' do
        expect { run(admin_password: 'fraca123') }.to raise_error(ActiveRecord::RecordInvalid) do |error|
          expect(error.message).not_to include('fraca123')
        end
        expect(Account.count).to eq(0)
      end
    end
  end
end
