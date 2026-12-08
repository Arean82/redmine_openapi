Redmine::AccessControl.map do |map|
  map.permission :view_api_documentation, {}, read: true
end

Redmine::Plugin.register :redmine_openapi do
  name 'Redmine OpenAPI & GraphQL'
  author 'Arean Narrayan'
  description 'Dynamic OpenAPI 3.0 / 3.1 / 3.2 spec generator (Swagger UI / RapiDoc / Stoplight Elements) and GraphQL explorer for Redmine core and plugins.'
  version '1.0.1'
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
    'graphql_infer_types'          => '1'
  }, partial: 'settings/openapi_settings'

  # Applies GraphQL extensions registered by any plugin. Runs after every
  # plugin initializer, so load order cannot hide a registration.
  initializer 'redmine_openapi.graphql_extensions',
              :after => :load_config_initializers do
    Rails.application.config.to_prepare do
      RedmineOpenapiSchema.apply_extensions! if defined?(RedmineOpenapiSchema)
    end
  end

  menu :admin_menu, :redmine_openapi,
       { controller: 'openapi', action: 'docs' },
       caption: :label_api_documentation,
       icon: 'help',
       html: { class: 'icon icon-help' }
end
