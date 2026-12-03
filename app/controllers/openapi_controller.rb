class OpenapiController < ApplicationController
  accept_api_auth :spec, :spec_yaml
  before_action :check_openapi_access

  def docs
    @cfg          = Setting.plugin_redmine_openapi || {}
    @ui_engine    = params[:ui].presence || @cfg['ui_engine'].presence || 'swagger'
    @spec_version = valid_spec_version(params[:spec].presence || @cfg['spec_version'])
    @base_path    = (@cfg['base_path'].presence || 'openapi').gsub(/[^a-zA-Z0-9_-]/, '')
    @spec_url     = "/#{@base_path}.json?spec=#{@spec_version}"
    @yaml_url     = "/#{@base_path}.yaml?spec=#{@spec_version}"
    @spec_data    = build_openapi_spec(@spec_version)
    @graphql_on   = @cfg['enable_graphql'].to_s == '1'
    render layout: 'base'
  end

  def spec
    version = valid_spec_version(params[:spec].presence || (Setting.plugin_redmine_openapi || {})['spec_version'])
    render json: build_openapi_spec(version)
  end

  def spec_yaml
    version = valid_spec_version(params[:spec].presence || (Setting.plugin_redmine_openapi || {})['spec_version'])
    render plain: build_openapi_spec(version).deep_stringify_keys.to_yaml, content_type: 'application/yaml'
  end

  private

  def check_openapi_access
    cfg = Setting.plugin_redmine_openapi || {}
    require_login if cfg['require_login'].to_s == '1'
  end

  def valid_spec_version(v)
    %w[3.0.3 3.1.0 3.2.0].include?(v.to_s) ? v.to_s : '3.1.0'
  end

  def build_openapi_spec(version)
    cfg             = Setting.plugin_redmine_openapi || {}
    include_plugins = cfg['include_plugins'].to_s == '1'
    cache_key       = "redmine_openapi_spec_#{version}_#{include_plugins}_#{request.base_url}"

    Rails.cache.fetch(cache_key) do
      compute_openapi_spec(version, include_plugins)
    end
  end

  def compute_openapi_spec(version, include_plugins)
    paths           = {}

    Rails.application.routes.routes.each do |route|
      raw_path = route.path.spec.to_s
      next if raw_path.start_with?('/rails', '/assets', '/cable', '/openapi', '/api_docs', '/graphql')

      ctrl = route.defaults[:controller].to_s
      act  = route.defaults[:action].to_s
      next if ctrl.blank? || act.blank?
      next if !include_plugins && plugin_controller?(ctrl)

      verb = route.verb.to_s.downcase
      next if verb.blank? || verb == 'options'

      # Convert Rails :param to OpenAPI {param} and strip (.:format)
      oa_path = raw_path.sub('(.:format)', '').gsub(/:([a-zA-Z_]\w*)/, '{\1}')
      oa_path = '/' if oa_path.blank?

      path_params = oa_path.scan(/\{([a-zA-Z_]\w*)\}/).flatten.map do |p|
        {
          name: p,
          in: 'path',
          required: true,
          schema: { type: 'string' }
        }
      end

      paths[oa_path] ||= {}
      paths[oa_path][verb] ||= {
        tags: [ctrl.tr('/', '_')],
        summary: "#{ctrl}##{act}",
        operationId: "#{verb}_#{ctrl.tr('/', '_')}_#{act}_#{paths[oa_path].size}",
        parameters: path_params,
        responses: {
          '200' => { description: 'Success' },
          '401' => { description: 'Unauthorized' },
          '404' => { description: 'Not Found' }
        }
      }
    end

    spec_doc = {
      openapi: version,
      info: {
        title: "#{Setting.app_title} API",
        version: '1.0.0',
        description: "Dynamically generated OpenAPI #{version} specification for Redmine core and installed plugins."
      },
      servers: [{ url: "#{request.base_url}#{Redmine::Utils.relative_url_root}" }],
      components: {
        securitySchemes: {
          RedmineApiKey: {
            type: 'apiKey',
            in: 'header',
            name: 'X-Redmine-API-Key'
          }
        }
      },
      security: [{ RedmineApiKey: [] }],
      paths: paths
    }

    if version.start_with?('3.1', '3.2')
      spec_doc[:jsonSchemaDialect] = 'https://spec.openapis.org/oas/3.1/dialect/base'
    end

    spec_doc
  end

  def plugin_controller?(ctrl)
    @plugin_prefixes ||= Redmine::Plugin.all.map(&:id).map(&:to_s)
    @plugin_prefixes.any? { |p| ctrl.start_with?(p) } ||
      Dir.glob(Rails.root.join('plugins/*/app/controllers/*_controller.rb')).any? do |f|
        File.basename(f, '_controller.rb') == ctrl.split('/').last
      end
  end
end
