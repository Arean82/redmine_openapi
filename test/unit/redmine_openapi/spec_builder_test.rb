require 'minitest/autorun'
require File.expand_path('../../../lib/redmine_openapi/route_path', __dir__)
require File.expand_path('../../../lib/redmine_openapi/spec_builder', __dir__)
require File.expand_path('../../../lib/redmine_openapi/spec_document', __dir__)

class RedmineOpenapiSpecBuilderTest < Minitest::Test
  ROUTES = [
    {path: '/issues(.:format)', controller: 'issues', action: 'index', verb: 'get'},
    {path: '/issues(.:format)', controller: 'issues', action: 'create', verb: 'post'},
    {path: '/issues/:id(.:format)', controller: 'issues', action: 'show', verb: 'get'},
    {path: '/attachments/download/:id(.:format)', controller: 'attachments', action: 'download', verb: 'get'},
    {path: '/attachments/download/:id/:filename(.:format)', controller: 'attachments', action: 'download', verb: 'get'},
    {path: '/attachments/thumbnail/:id(/:size)(.:format)', controller: 'attachments', action: 'thumbnail', verb: 'get'},
    {path: '/projects/:id/repository/:repository_id/show/*path(.:format)', controller: 'repositories', action: 'show', verb: 'get'},
    {path: '/uploads', controller: 'attachments', action: 'upload', verb: 'post'},
    {path: '/', controller: 'welcome', action: 'index', verb: 'get'}
  ].freeze

  API_CAPABLE = lambda do |ctrl, act|
    (ctrl == 'issues' && act == 'index') || (ctrl == 'attachments' && act == 'upload')
  end

  def paths
    @paths ||= RedmineOpenapi::SpecBuilder.build(ROUTES, api_capable: API_CAPABLE).first
  end

  def tags
    @tags ||= RedmineOpenapi::SpecBuilder.build(ROUTES, api_capable: API_CAPABLE).last
  end

  def document(version = '3.1.0')
    RedmineOpenapi::SpecDocument.build(
      version: version,
      title: 'Sample',
      server_url: 'http://localhost:3000',
      paths: paths,
      tags: tags,
      oauth_root: '/redmine'
    )
  end

  def operations
    @operations ||= paths.values.flat_map(&:values)
  end

  def test_paths_are_valid_openapi_templates
    assert paths.any?

    paths.each_key do |path|
      assert path.start_with?('/'), "path must be absolute: #{path}"
      refute_includes path, '(', path
      refute_includes path, ')', path
      refute_includes path, ':', path
      refute_includes path, '*', path
    end
  end

  def test_operation_ids_are_unique
    ids = operations.map { |operation| operation[:operationId] }

    assert_equal ids.size, ids.uniq.size
  end

  def test_optional_segments_are_expanded
    assert_includes paths.keys, '/attachments/thumbnail/{id}'
    assert_includes paths.keys, '/attachments/thumbnail/{id}/{size}'
  end

  def test_glob_segments_are_converted
    assert_includes paths.keys, '/projects/{id}/repository/{repository_id}/show/{path}'
  end

  def test_path_parameters_are_required
    operations.each do |operation|
      operation[:parameters].each do |parameter|
        assert_equal 'path', parameter[:in]
        assert parameter[:required], "path parameter #{parameter[:name]} must be required"
      end
    end
  end

  def test_capable_read_operation_declares_optional_security
    operation = paths['/issues']['get']

    assert_equal [{RedmineApiKey: []}, {Oauth2: []}, {}], operation[:security]
    assert operation[:responses]['200'][:content]
  end

  def test_capable_write_operation_has_request_body
    operation = paths['/uploads']['post']

    assert operation[:requestBody]
    assert_equal 'application/json', operation[:requestBody][:content].keys.first
  end

  def test_non_capable_operation_has_no_security_or_body
    operation = paths['/issues']['post']

    refute operation.key?(:security)
    refute operation.key?(:requestBody)
    refute operation[:responses]['200'][:content]
  end

  def test_tags_are_collected
    assert_equal %w[attachments issues repositories welcome], tags.keys.sort
    tags.each_value { |description| assert description.include?('controller') }
  end

  def test_document_envelope
    spec = document

    assert_equal '3.1.0', spec[:openapi]
    assert_equal 'Sample API', spec[:info][:title]
    assert_equal 'https://spec.openapis.org/oas/3.1/dialect/base', spec[:jsonSchemaDialect]
    assert_equal 'http://localhost:3000', spec[:servers].first[:url]
    assert_equal 'X-Redmine-API-Key', spec[:components][:securitySchemes][:RedmineApiKey][:name]
    assert_equal '/redmine/oauth/authorize',
                 spec[:components][:securitySchemes][:Oauth2][:flows][:authorizationCode][:authorizationUrl]
    assert_equal '/redmine/oauth/token',
                 spec[:components][:securitySchemes][:Oauth2][:flows][:authorizationCode][:tokenUrl]
    assert_equal spec[:tags].map { |tag| tag[:name] }.sort, %w[attachments issues repositories welcome]
  end

  def test_document_omits_json_schema_dialect_for_30
    refute document('3.0.3').key?(:jsonSchemaDialect)
  end

  def test_api_only_drops_actions_without_api_authentication
    paths, = RedmineOpenapi::SpecBuilder.build(
      ROUTES, api_capable: API_CAPABLE, api_only: true
    )

    paths.each_value do |operations|
      operations.each_value do |operation|
        assert operation.key?(:security), "an operation without API auth was kept: #{operation[:summary]}"
      end
    end
  end
end
