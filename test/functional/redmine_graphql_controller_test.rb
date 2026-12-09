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

  # Generated query fields that can be called without arguments, in order.
  def argument_free_query_fields(limit = 20)
    names = []
    RedmineOpenapiSchema.query.fields.each do |name, field|
      required = field.arguments.values.select { |argument| argument.type.non_null? }
      names << name if required.empty?
      break if names.size >= limit
    end
    names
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
    contributed = RedmineOpenapi::Graphql::Registry.query_fields.keys.map(&:to_s)
    generated = names - contributed

    refute_empty generated
    generated.each { |name| assert name.downcase.start_with?('get'), "#{name} is not a generated GET field" }
  end

  # A typed field is one whose response shape was sampled, which only happens
  # for an endpoint the sampler could read anonymously. Executing it proves the
  # whole path: schema -> executor -> REST route -> typed JSON.
  def test_a_typed_field_returns_real_data
    log_user('admin', 'admin')
    name, field = RedmineOpenapiSchema.query.fields.find do |_, candidate|
      candidate.arguments.values.none? { |argument| argument.type.non_null? } &&
        candidate.type.unwrap != RedmineOpenapi::Graphql::JsonScalar
    end

    skip 'no typed generated field' if name.nil?

    query = "{ #{name} #{selection_for(field.type.unwrap, 2)} }"

    body = execute_query(query)

    assert_response :success
    assert_nil body['errors'], "typed field #{name} failed: #{body['errors'].inspect}"
    assert body['data'].key?(name)

    data = body['data'][name]
    refute data.is_a?(Hash) && data.key?('status') && data.key?('body'),
           "upstream status returned as data: #{data.inspect}"
  end

  # Builds a nested selection down to scalar fields, because a generated object
  # type cannot be selected without one.
  def selection_for(type, depth)
    return '' if depth.zero? || !type.respond_to?(:fields)

    children = type.fields.map do |child_name, child|
      inner = child.type.unwrap
      nested = selection_for(inner, depth - 1)
      nested.empty? ? nil : "#{child_name} #{nested}"
    end.compact

    nested_selection = type.fields.keys.find do |child_name|
      !type.fields[child_name].type.unwrap.respond_to?(:fields)
    end

    parts = []
    parts << nested_selection.to_s unless nested_selection.nil?
    parts.concat(children.first(1))
    parts = parts.uniq.reject(&:empty?)
    parts.empty? ? '' : "{ #{parts.join(' ')} }"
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
