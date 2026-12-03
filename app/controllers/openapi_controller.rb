require 'digest'

class OpenapiController < ApplicationController
  DEFAULT_BASE_PATH = 'openapi'
  UI_ENGINES = %w[swagger rapidoc elements].freeze
  DEFAULT_UI_ENGINE = 'swagger'
  API_DOCS_PERMISSION = :view_api_documentation
  EXCLUDED_PATH_PREFIXES = %w[/rails /assets /cable /api_docs /graphql].freeze
  SPEC_CACHE_VERSION = 'v3'
  SPEC_CACHE_TTL = 10.minutes

  accept_api_auth :spec, :spec_yaml
  before_action :check_openapi_access

  def docs
    @cfg          = plugin_settings
    @ui_engine    = valid_ui_engine(params[:ui_engine].presence || @cfg['ui_engine'])
    @spec_version = valid_spec_version(params[:spec_version].presence || @cfg['spec_version'])
    @spec_url     = openapi_spec_json_path(spec: @spec_version)
    @yaml_url     = openapi_spec_yaml_path(spec: @spec_version)
    @viewer_url   = openapi_viewer_path(engine: @ui_engine, version: spec_version_token(@spec_version))
    @graphql_on   = @cfg['enable_graphql'].to_s == '1'
    render layout: 'base'
  end

  # Renders a bare viewer document for one engine. Served from a real,
  # parameterless URL so the embedded UI sees an empty query string and a
  # normal document origin (both Swagger UI and Stoplight Elements require it).
  def viewer
    @engine = ui_engine_or_nil(params[:engine])
    return render_404 if @engine.nil?

    spec_version = version_from_token(params[:version])
    @spec_url = openapi_spec_json_path(spec: spec_version)
    render layout: false
  end

  def spec
    version = valid_spec_version(params[:spec].presence || plugin_settings['spec_version'])
    return if spec_not_modified?(version)

    render json: build_openapi_spec(version)
  end

  def spec_yaml
    version = valid_spec_version(params[:spec].presence || plugin_settings['spec_version'])
    return if spec_not_modified?(version)

    render plain: build_openapi_spec(version).deep_stringify_keys.to_yaml, content_type: 'text/yaml'
  end

  private

  # Stored settings may predate a key, so registered defaults fill the gaps.
  def plugin_settings
    @plugin_settings ||=
      begin
        defaults = (Redmine::Plugin.find(:redmine_openapi).settings || {})[:default] || {}
        defaults.merge(Setting.plugin_redmine_openapi || {})
      rescue StandardError
        Setting.plugin_redmine_openapi || {}
      end
  end

  # One filter for both gates: rendering twice from two filters would raise.
  def check_openapi_access
    if plugin_settings['require_login'].to_s == '1' && !require_login
      return false
    end

    return true if User.current.allowed_to_globally?(API_DOCS_PERMISSION)

    deny_access
  end

  def valid_spec_version(value)
    RedmineOpenapi::SpecVersion.normalize(value)
  end

  def valid_ui_engine(value)
    ui_engine_or_nil(value) || DEFAULT_UI_ENGINE
  end

  def spec_version_token(version)
    RedmineOpenapi::SpecVersion.token_for(version)
  end

  def version_from_token(token)
    RedmineOpenapi::SpecVersion.version_for(token)
  end

  def ui_engine_or_nil(value)
    value = value.to_s
    UI_ENGINES.include?(value) ? value : nil
  end

  def include_plugins?
    plugin_settings['include_plugins'].to_s == '1'
  end

  def sanitized_base_path
    raw = plugin_settings['base_path'].to_s
    cleaned = raw.each_char.select { |char| base_path_char?(char) }.join
    cleaned = DEFAULT_BASE_PATH if cleaned.empty?
    cleaned = DEFAULT_BASE_PATH if reserved_path_segments.include?(cleaned)
    cleaned
  end

  def base_path_char?(char)
    char == '_' || char == '-' ||
      ('a'..'z').cover?(char) || ('A'..'Z').cover?(char) || ('0'..'9').cover?(char)
  end

  # Top level path segments already used by other routes.
  def reserved_path_segments
    @reserved_path_segments ||= Rails.application.routes.routes.map do |route|
      next if route.defaults[:controller].to_s == 'openapi'

      route.path.spec.to_s.split('/')[1].presence
    end.compact.uniq
  end

  def build_openapi_spec(version)
    Rails.cache.fetch(spec_cache_key(version, include_plugins?), expires_in: SPEC_CACHE_TTL) do
      compute_openapi_spec(version)
    end
  end

  # The key carries everything the document depends on, so installing a plugin,
  # editing settings or changing the app title produces a new cache entry.
  def spec_cache_key(version, include_plugins)
    plugins = Redmine::Plugin.all.map { |plugin| "#{plugin.id}@#{plugin.version}" }.sort.join(',')
    settings = plugin_settings.to_a.map { |key, value| "#{key}=#{value}" }.sort.join('&')
    fingerprint =
      Digest::MD5.hexdigest([plugins, settings, Setting.app_title.to_s].join('|'))
    route_count = Rails.application.routes.routes.size

    [
      'redmine_openapi_spec', SPEC_CACHE_VERSION, version, include_plugins,
      route_count, fingerprint, request.base_url
    ].join('_')
  end

  # Sends 304 Not Modified when the client already holds this exact document.
  def spec_not_modified?(version)
    !stale?(etag: spec_cache_key(version, include_plugins?), public: false)
  end

  def compute_openapi_spec(version)
    paths, tags = RedmineOpenapi::SpecBuilder.build(route_descriptors, api_capable: method(:api_capable?))

    RedmineOpenapi::SpecDocument.build(
      version: version,
      title: Setting.app_title,
      server_url: "#{request.base_url}#{Redmine::Utils.relative_url_root}",
      paths: paths,
      tags: tags,
      oauth_root: Redmine::Utils.relative_url_root.to_s
    )
  end

  # Rails routes reduced to what the builder needs.
  def route_descriptors
    excluded = excluded_path_prefixes
    plugin_controllers = plugin_controller_names unless include_plugins?
    descriptors = []

    Rails.application.routes.routes.each do |route|
      raw_path = route.path.spec.to_s
      next if excluded.any? { |prefix| raw_path.start_with?(prefix) }

      ctrl = route.defaults[:controller].to_s
      act  = route.defaults[:action].to_s
      next if ctrl.blank? || act.blank?
      next if plugin_controllers&.include?(ctrl)

      descriptors << {
        path: raw_path,
        controller: ctrl,
        action: act,
        verb: route.verb.to_s.downcase
      }
    end

    descriptors
  end

  # Include the configured base path so a renamed docs endpoint never
  # documents itself, and the fixed engine endpoints are always excluded.
  def excluded_path_prefixes
    EXCLUDED_PATH_PREFIXES + ["/#{sanitized_base_path}"]
  end

  # Controller paths of every installed plugin, collected once per build.
  def plugin_controller_names
    names = []
    Redmine::Plugin.all.each do |plugin|
      base = Rails.root.join('plugins', plugin.id.to_s, 'app', 'controllers')
      next unless File.directory?(base)

      base_path = base.to_s
      Dir.glob(base.join('**', '*_controller.rb')).each do |file|
        path = file.to_s
        next unless path.start_with?("#{base_path}/")

        names << path[(base_path.length + 1)..].to_s.delete_suffix('_controller.rb')
      end
    end
    names
  end

  # True when the controller action accepts API key / OAuth authentication.
  def api_capable?(ctrl, act)
    @api_auth_actions ||= {}
    actions = @api_auth_actions[ctrl]
    if actions.nil?
      klass = controller_class_name(ctrl).safe_constantize
      actions = klass.respond_to?(:accept_api_auth) ? klass.accept_api_auth.map(&:to_s) : []
      @api_auth_actions[ctrl] = actions
    end
    actions.include?(act)
  rescue StandardError
    @api_auth_actions[ctrl] = []
    false
  end

  def controller_class_name(ctrl)
    modules = ctrl.split('/').map do |segment|
      segment.split('_').map do |word|
        word.empty? ? word : word[0].upcase + word[1..].to_s
      end.join
    end
    "#{modules.join('::')}Controller"
  end
end
