# The base path and GraphQL routes are read once at boot; changing them
# requires a restart.
settings =
  begin
    Setting.plugin_redmine_openapi || {}
  rescue StandardError => e
    warn "redmine_openapi: unable to read plugin settings at boot " \
         "(#{e.class}: #{e.message}); using defaults"
    {}
  end

sanitize_segment = lambda do |value|
  value.to_s.each_char.select do |char|
    char == '_' || char == '-' ||
      ('a'..'z').cover?(char) || ('A'..'Z').cover?(char) || ('0'..'9').cover?(char)
  end.join
end

# Top level segments Redmine and common plugins already use. A plugin route is
# loaded after the core routes, so reusing one of these would make the
# documentation unreachable. Kept static on purpose: the route table is being
# built while this file runs, so it must not be inspected here.
RESERVED_SEGMENTS = %w[
  account activity admin api_docs attachments atom boards calendar csv gantt
  graphql_docs help import issues login logout mail_handler my news oauth
  plugins preview projects queries reports roadmap search settings spent_time
  sys time_entries uploads users versions welcome wiki
].freeze

base = sanitize_segment.call(settings['base_path'])
base = 'openapi' if base.empty?
base = 'openapi' if RESERVED_SEGMENTS.include?(base)

# Version tokens instead of dotted versions: Rails dynamic segments never
# match a dot, so "/openapi_viewer/swagger/3.1.0" can never route.
get base,           to: 'openapi#docs',      as: 'openapi_docs',      format: false
get "#{base}_viewer/:engine/:version", to: 'openapi#viewer', as: 'openapi_viewer', format: false
get "#{base}.json", to: 'openapi#spec',      as: 'openapi_spec_json'
get "#{base}.yaml", to: 'openapi#spec_yaml', as: 'openapi_spec_yaml'

# Always keep /openapi fallback if base_path is customized
if base != 'openapi'
  get 'openapi',      to: 'openapi#docs', format: false
  get 'openapi_viewer/:engine/:version', to: 'openapi#viewer', format: false
  get 'openapi.json', to: 'openapi#spec'
  get 'openapi.yaml', to: 'openapi#spec_yaml'
end

if settings['enable_graphql'].to_s != '0'
  post 'graphql',      to: 'redmine_graphql#execute'
  get  'graphql_docs', to: 'redmine_graphql#graphiql', as: 'redmine_graphql_docs'
end
