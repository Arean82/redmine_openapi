require File.expand_path('../../test_helper', __FILE__)

class OpenapiControllerTest < RedmineOpenapi::IntegrationTest
  def setup
    super
    Setting.plugin_redmine_openapi = {
      'ui_engine' => 'swagger',
      'base_path' => 'openapi',
      'spec_version' => '3.1.0',
      'include_plugins' => '1',
      'enable_graphql' => '1',
      'require_login' => '1'
    }
  end

  def teardown
    Setting.plugin_redmine_openapi = {}
    super
  end

  def json_spec(params = {})
    get '/openapi.json', params: params
    assert_response :success
    JSON.parse(response.body)
  end

  def test_docs_requires_login
    get '/openapi'

    assert_response :redirect
  end

  def test_spec_requires_login
    get '/openapi.json'

    assert_response :redirect
  end

  def test_admin_can_view_docs
    log_user('admin', 'admin')
    get '/openapi'

    assert_response :success
    assert_select 'iframe#openapi-frame'
  end

  def test_admin_can_fetch_json_spec
    log_user('admin', 'admin')
    spec = json_spec

    assert RedmineOpenapi::SpecVersion.valid?(spec['openapi'])
    assert spec['paths'].is_a?(Hash)
    assert spec['paths'].any?
    assert spec['components']['securitySchemes']['RedmineApiKey']
    assert spec['components']['securitySchemes']['Oauth2']
    assert spec['tags'].any?
  end

  def test_json_spec_paths_are_valid_templates
    log_user('admin', 'admin')
    spec = json_spec

    spec['paths'].each_key do |path|
      assert path.start_with?('/'), path
      refute_includes path, '(', path
      refute_includes path, ')', path
      refute_includes path, ':', path
      refute_includes path, '*', path
    end
  end

  def test_json_spec_operation_ids_are_unique
    log_user('admin', 'admin')
    spec = json_spec
    ids = spec['paths'].values.flat_map(&:values).map { |operation| operation['operationId'] }

    assert_equal ids.size, ids.uniq.size
    refute_includes ids, nil
  end

  def test_json_spec_honours_spec_version
    log_user('admin', 'admin')

    assert_equal '3.0.3', json_spec(spec: '3.0.3')['openapi']
  end

  def test_json_spec_falls_back_for_unknown_version
    log_user('admin', 'admin')

    assert_equal '3.1.0', json_spec(spec: '9.9.9')['openapi']
  end

  def test_yaml_spec
    log_user('admin', 'admin')
    get '/openapi.yaml'

    assert_response :success
    assert_equal 'text/yaml', response.media_type
    spec = YAML.safe_load(response.body)

    assert spec['paths'].is_a?(Hash)
  end

  def test_json_spec_supports_conditional_get
    log_user('admin', 'admin')
    get '/openapi.json'
    assert_response :success
    etag = response.headers['ETag']
    assert etag.present?

    get '/openapi.json', headers: {'HTTP_IF_NONE_MATCH' => etag}

    assert_response :not_modified
  end

  def test_viewer_requires_login
    get '/openapi_viewer/swagger/310'

    assert_response :redirect
  end

  def test_viewer_renders_for_each_engine
    log_user('admin', 'admin')

    %w[swagger rapidoc elements].each do |engine|
      get "/openapi_viewer/#{engine}/310"

      assert_response :success
      assert_select '#openapi-viewer'
      assert_includes response.body, 'openapi.json?spec=3.1.0'
    end
  end

  def test_viewer_rejects_unknown_engine
    log_user('admin', 'admin')
    get '/openapi_viewer/unknown/310'

    assert_response :not_found
  end

  def test_viewer_falls_back_for_unknown_version
    log_user('admin', 'admin')
    get '/openapi_viewer/swagger/999'

    assert_response :success
    assert_includes response.body, 'spec=3.1.0'
  end

  def test_docs_page_links_every_engine_and_version_to_a_dot_free_url
    log_user('admin', 'admin')
    tokens = {'3.0.3' => '303', '3.1.0' => '310', '3.2.0' => '320'}

    %w[swagger rapidoc elements].each do |engine|
      tokens.each do |version, token|
        get '/openapi', params: {spec_version: version, ui_engine: engine}

        assert_response :success
        assert_select 'iframe#openapi-frame[src=?]', "/openapi_viewer/#{engine}/#{token}",
                      "#{engine}/#{version} should embed the #{token} token"
      end
    end
  end

  def test_viewer_maps_token_to_spec_version
    log_user('admin', 'admin')
    tokens = {'303' => '3.0.3', '310' => '3.1.0', '320' => '3.2.0'}

    tokens.each do |token, version|
      get "/openapi_viewer/swagger/#{token}"

      assert_response :success
      assert_includes response.body, "openapi.json?spec=#{version}",
                      "#{token} should request #{version}"
    end
  end

  def test_viewer_url_contains_no_dot
    # Regression guard: a dotted version can never match a Rails dynamic segment.
    log_user('admin', 'admin')
    get '/openapi'

    src = css_select('iframe#openapi-frame').first['src']

    assert src.present?
    refute_includes src, '3.1.0'
    segments = src.split('/')
    assert_equal ['', 'openapi_viewer', 'swagger', '310'], segments
  end

  def test_docs_page_embeds_parameterless_viewer
    log_user('admin', 'admin')
    get '/openapi', params: {spec_version: '3.0.3', ui_engine: 'rapidoc'}

    assert_response :success
    assert_select 'iframe#openapi-frame[src=?]', '/openapi_viewer/rapidoc/303'
  end

  def test_docs_page_accepts_viewer_parameters
    log_user('admin', 'admin')
    get '/openapi', params: {spec_version: '3.0.3', ui_engine: 'elements'}

    assert_response :success
    assert_select 'iframe#openapi-frame'
  end

  def test_docs_page_ignores_swagger_config_parameters
    # Regression: a "spec" query parameter used to replace Swagger UI's spec object.
    log_user('admin', 'admin')
    get '/openapi', params: {spec: '3.1.0', ui: 'swagger'}

    assert_response :success
    assert_select 'iframe#openapi-frame'
  end

  def test_user_with_granted_permission_can_view_docs
    grant_api_documentation_permission
    log_user('jsmith', 'jsmith')
    get '/openapi'

    assert_response :success
    assert_select 'iframe#openapi-frame'
  end

  def test_user_with_granted_permission_can_fetch_spec
    grant_api_documentation_permission
    log_user('jsmith', 'jsmith')
    get '/openapi.json'

    assert_response :success
    assert JSON.parse(response.body)['paths'].any?
  end

  def test_user_without_permission_is_forbidden
    log_user('jsmith', 'jsmith')
    get '/openapi'

    assert_response :forbidden
  end

  def test_user_without_permission_cannot_fetch_spec
    log_user('jsmith', 'jsmith')
    get '/openapi.json'

    assert_response :forbidden
  end
end
