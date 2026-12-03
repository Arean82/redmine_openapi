base = (Setting.plugin_redmine_openapi['base_path'].presence || 'openapi').gsub(%r{[^a-zA-Z0-9_-]}, '') rescue 'openapi'
base = 'openapi' if base.blank?

get base,           to: 'openapi#docs',      as: 'openapi_docs'
get "#{base}.json", to: 'openapi#spec',      as: 'openapi_spec_json'
get "#{base}.yaml", to: 'openapi#spec_yaml', as: 'openapi_spec_yaml'

# Always keep /openapi fallback if base_path is customized
if base != 'openapi'
  get 'openapi',      to: 'openapi#docs'
  get 'openapi.json', to: 'openapi#spec'
  get 'openapi.yaml', to: 'openapi#spec_yaml'
end

post 'graphql',      to: 'redmine_graphql#execute'
get  'graphql_docs', to: 'redmine_graphql#graphiql', as: 'redmine_graphql_docs'
