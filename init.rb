Redmine::AccessControl.map do |map|
  map.permission :view_api_documentation, {}, read: true
end

Redmine::Plugin.register :redmine_openapi do
  name 'Redmine OpenAPI & GraphQL'
  author 'Arean Narrayan'
  description 'Dynamic OpenAPI 3.0 / 3.1 / 3.2 spec generator (Swagger UI / RapiDoc / Stoplight Elements) and GraphQL explorer for Redmine core and plugins.'
  version '1.1.0'
  url 'https://github.com/Arean82/redmine_openapi'
  author_url 'https://github.com/Arean82'
  requires_redmine version_or_higher: '6.0.0'

  settings default: {
    'ui_engine'       => 'swagger',
    'base_path'       => 'openapi',
    'spec_version'    => '3.1.0',
    'include_plugins' => '1',
    'enable_graphql'  => '1',
    'require_login'   => '1',
    'graphql_enable_mutations' => '1',
    'graphql_max_depth'           => '12',
    'graphql_max_complexity'      => '500',
    'graphql_rest_cost'           => '10',
    'graphql_enable_introspection' => '1',
    'graphql_infer_types'          => '1',
    'graphql_sampling_api_key'     => ''
  }, partial: 'settings/openapi_settings'

  menu :admin_menu, :redmine_openapi,
       { controller: 'openapi', action: 'docs' },
       caption: :label_api_documentation,
       icon: 'help',
       html: { class: 'icon icon-help' }
end

# Applies the GraphQL extensions registered by any plugin. `to_prepare` runs
# after every plugin has been loaded, so load order cannot hide a registration.
Rails.configuration.to_prepare do
  begin
    RedmineOpenapiSchema.apply_extensions!
  rescue NameError
    # The schema constant is absent only when the plugin is being removed.
    nil
  end
end
