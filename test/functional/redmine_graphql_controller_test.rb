require File.expand_path('../../test_helper', __FILE__)

# The GraphQL surface is generated from the OpenAPI document, so these tests
# never name a model or a hand-written field: they assert the generated shape.
class RedmineGraphqlControllerTest < RedmineOpenapi::IntegrationTest
  def setup
    super
    Setting.plugin_redmine_openapi = {
      'ui_engine' => 'swagger',
      'base_path' => 'openapi',
      'spec_version' => '3.1.0',
      'include_plugins' => '1',
      'enable_graphql' => '1',
      'require_login' => '1',
      'graphql_enable_mutations' => '1'
    }
  end

  def teardown
    Setting.plugin_redmine_openapi = {}
    super
  end

  def execute_query(query, variables: nil)
    params = { query: query }
    params[:variables] = variables if variables
    post '/graphql', params: params
    JSON.parse(response.body)
  end

  # First generated query field that can be called without arguments.
  def argument_free_query_field
    RedmineOpenapiSchema.query.fields.each do |name, field|
      required = field.arguments.values.select { |argument| argument.type.non_null? }
      return name if required.empty?
    end
    nil
  end

  def test_graphql_requires_login
    post '/graphql', params: {query: '{ __typename }'}

    assert_response :redirect
  end

  def test_admin_can_execute_query
    log_user('admin', 'admin')
    body = execute_query('{ __schema { queryType { name } } }')

    assert_response :success
    assert_nil body['errors']
    assert_equal 'Query', body.dig('data', '__schema', 'queryType', 'name')
  end

  def test_user_with_granted_permission_can_execute_query
    grant_api_documentation_permission
    log_user('jsmith', 'jsmith')
    body = execute_query('{ __typename }')

    assert_response :success
    assert_nil body['errors']
    assert_equal 'Query', body['data']['__typename']
  end

  def test_user_without_permission_is_forbidden
    log_user('jsmith', 'jsmith')
    post '/graphql', params: {query: '{ __typename }'}

    assert_response :forbidden
  end

  def test_query_type_exposes_generated_fields
    log_user('admin', 'admin')
    body = execute_query('{ __schema { queryType { fields { name } } } }')

    assert_response :success
    names = body.dig('data', '__schema', 'queryType', 'fields').map { |field| field['name'] }

    refute_empty names
    names.each { |name| assert name.downcase.start_with?('get'), "#{name} is not a generated GET field" }
  end

  def test_generated_field_is_executable
    log_user('admin', 'admin')
    name = argument_free_query_field

    skip 'no argument-free generated field' if name.nil?

    body = execute_query("{ #{name} }")

    assert_response :success
    assert_nil body['errors']
    assert body['data'].key?(name)
  end

  def test_extension_field_is_queryable
    log_user('admin', 'admin')
    RedmineOpenapi::Graphql::Registry.register_query_field(:redmineOpenapiProbe) do |query_type|
      query_type.field :redmineOpenapiProbe, String, null: false
      query_type.define_method(:redmineOpenapiProbe) { 'probe' }
    end

    body = execute_query('{ redmineOpenapiProbe }')

    assert_response :success
    if body['errors'].nil?
      assert_equal 'probe', body['data']['redmineOpenapiProbe']
    else
      flunk "extension field not exposed: #{body['errors'].inspect}"
    end
  end

  def test_invalid_variables_are_reported
    log_user('admin', 'admin')
    post '/graphql', params: {query: '{ __typename }', variables: '{not json'}

    assert_response :bad_request
    body = JSON.parse(response.body)
    assert_equal 'BAD_VARIABLES', body['errors'].first['extensions']['code']
  end
end
