# Cria o primeiro super admin sem passar pelo onboarding do navegador, que nao
# pede autenticacao. Usado por ambientes publicados na internet, antes de o
# servidor web subir (deploy/dev/docker-compose.yml). Com um super admin ja
# criado, so garante que o onboarding esta fechado.
namespace :instance do
  desc 'Cria o super admin de BOOTSTRAP_ADMIN_EMAIL e BOOTSTRAP_ADMIN_PASSWORD e fecha o onboarding'
  task bootstrap_admin: :environment do
    unless SuperAdmin.exists?
      email = ENV.fetch('BOOTSTRAP_ADMIN_EMAIL', nil)
      password = ENV.fetch('BOOTSTRAP_ADMIN_PASSWORD', nil)
      raise 'Defina BOOTSTRAP_ADMIN_EMAIL e BOOTSTRAP_ADMIN_PASSWORD' if email.blank? || password.blank?

      AccountBuilder.new(
        account_name: 'Desenvolvimento',
        user_full_name: 'Admin',
        email: email,
        user_password: password,
        super_admin: true,
        confirmed: true
      ).perform
      puts 'Super admin criado'
    end

    Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
  end
end
