require 'rails_helper'

RSpec.describe 'API Base', type: :request do
  describe 'request to api base url' do
    it 'returns api version' do
      get '/api/'
      expect(response).to have_http_status(:success)
      expect(response.body).to include(Chatwoot.config[:version])
      expect(response.body).to include('queue_services')
      expect(response.body).to include('data_services')
    end
  end

  describe 'data_services' do
    # Uma conexao nova, como a que o pool entrega apos o boot ou apos descartar
    # as ociosas: o socket so abre quando alguem a usa. Chama o metodo direto
    # porque, numa requisicao de teste, outra consulta abriria a conexao antes.
    def data_services_with(overrides = {})
      config = ActiveRecord::Base.connection_db_config.configuration_hash.merge(overrides)
      connection = ActiveRecord::ConnectionAdapters::PostgreSQLAdapter.new(config)
      allow(ActiveRecord::Base).to receive(:connection).and_return(connection)

      ApiController.new.send(:postgres_status)
    ensure
      connection&.disconnect!
    end

    it 'is ok when the connection was not opened yet' do
      expect(data_services_with).to eq('ok')
    end

    it 'is failing when the database server is unreachable' do
      expect(data_services_with(host: '127.0.0.1', port: 1)).to eq('failing')
    end

    it 'is failing when the database does not exist' do
      expect(data_services_with(database: 'banco_que_nao_existe')).to eq('failing')
    end
  end
end
