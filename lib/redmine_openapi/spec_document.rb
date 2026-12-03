module RedmineOpenapi
  # Assembles the OpenAPI document envelope around generated paths.
  module SpecDocument
    AUTHORIZE_PATH = '/oauth/authorize'
    TOKEN_PATH = '/oauth/token'
    API_KEY_HEADER = 'X-Redmine-API-Key'
    JSON_SCHEMA_DIALECT = 'https://spec.openapis.org/oas/3.1/dialect/base'

    module_function

    def build(version:, title:, server_url:, paths:, tags:, oauth_root: '')
      document = {
        openapi: version,
        info: {
          title: "#{title} API",
          version: '1.0.0',
          description: "Dynamically generated OpenAPI #{version} specification built from the Rails routes of " \
                       "Redmine core and installed plugins. Routes that accept API authentication advertise " \
                       "the #{API_KEY_HEADER} and OAuth2 schemes; HTML views are listed as well and use " \
                       "session authentication."
        },
        servers: [{url: server_url}],
        tags: tags.map { |name, description| {name: name, description: description} },
        components: {
          securitySchemes: {
            RedmineApiKey: {
              type: 'apiKey',
              in: 'header',
              name: API_KEY_HEADER
            },
            Oauth2: oauth2(oauth_root)
          }
        },
        paths: paths
      }

      if version.start_with?('3.1', '3.2')
        document[:jsonSchemaDialect] = JSON_SCHEMA_DIALECT
      end

      document
    end

    def oauth2(root)
      {
        type: 'oauth2',
        flows: {
          authorizationCode: {
            authorizationUrl: "#{root}#{AUTHORIZE_PATH}",
            tokenUrl: "#{root}#{TOKEN_PATH}",
            scopes: {}
          }
        }
      }
    end
  end
end
