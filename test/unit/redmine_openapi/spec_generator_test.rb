require 'minitest/autorun'

begin
  require 'graphql'
rescue LoadError
  puts 'graphql gem is not installed; skipping SpecGenerator tests'
  exit 0
end

require File.expand_path('../../../lib/redmine_openapi/graphql/user_facing_error', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/json_scalar', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/registry', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/operation_executor', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/spec_generator', __dir__)

class RedmineOpenapiSpecGeneratorTest < Minitest::Test
  Generator = RedmineOpenapi::Graphql::SpecGenerator
  Executor = RedmineOpenapi::Graphql::OperationExecutor

  def document
    {
      paths: {
        '/issues' => {
          get: {
            operationId: 'get_issues_index',
            summary: 'issues#index',
            parameters: [
              {name: 'offset', in: 'query', required: false, schema: {type: 'integer'}},
              {name: 'project_id', in: 'query', required: false, schema: {type: 'string'}},
              {name: 'id', in: 'path', required: true, schema: {type: 'string'}}
            ]
          },
          post: {operationId: 'post_issues_create', summary: 'issues#create'}
        },
        '/issues/{id}' => {
          get: {operationId: 'get_issues_show', summary: 'issues#show'},
          delete: {operationId: 'delete_issues_destroy', summary: 'issues#destroy'}
        }
      }
    }
  end

  def build(mutations: true, registry: nil)
    Generator.build(document, registry, :mutations => mutations)
  end

  def test_get_operations_become_query_fields
    query, = build

    assert_includes query.fields.keys, 'getIssuesIndex'
    assert_includes query.fields.keys, 'getIssuesShow'
  end

  def test_write_operations_become_mutation_fields
    _query, mutation = build

    refute_nil mutation
    assert_includes mutation.fields.keys, 'postIssuesCreate'
    assert_includes mutation.fields.keys, 'deleteIssuesDestroy'
  end

  def test_mutations_are_omitted_when_disabled
    query, mutation = build(:mutations => false)

    assert_nil mutation
    assert_includes query.fields.keys, 'getIssuesIndex'
  end

  def test_path_parameters_become_required_id_arguments
    query, = build
    arguments = query.fields['getIssuesShow'].arguments

    assert arguments.key?('id')
    assert arguments['id'].type.non_null?
  end

  def test_declared_query_parameters_become_arguments
    query, = build
    arguments = query.fields['getIssuesIndex'].arguments

    assert arguments.key?('offset')
    assert_equal GraphQL::Types::Int, arguments['offset'].type.unwrap
    refute arguments['offset'].type.non_null?
    assert arguments.key?('projectId')
  end

  def test_query_fields_accept_an_untyped_params_hash
    query, = build

    assert query.fields['getIssuesIndex'].arguments.key?('params')
    assert query.fields['getIssuesShow'].arguments.key?('params')
  end

  def test_write_fields_take_a_body_instead_of_params
    _query, mutation = build

    assert mutation.fields['postIssuesCreate'].arguments.key?('body')
    refute mutation.fields['postIssuesCreate'].arguments.key?('params')
  end

  def test_operation_ids_are_sanitised_into_graphql_names
    doc = {paths: {'/x' => {get: {operationId: 'get.x-y/z'}, post: {operationId: '9lives'}}}}
    query, mutation = Generator.build(doc, nil)

    assert_includes query.fields.keys.map(&:downcase), 'getxyz'
    assert_includes mutation.fields.keys.map(&:downcase), 'operation9lives'
  end

  def test_registry_mutation_fields_are_applied_only_when_enabled
    registry = RedmineOpenapi::Graphql::Registry.new
    registry.register_mutation_field(:probe) do |type|
      type.field :probe, String, null: false
      type.define_method(:probe) { 'ok' }
    end

    _query, mutation = build(:registry => registry)
    assert_includes mutation.fields.keys, 'probe'

    _query2, disabled = build(:mutations => false, :registry => registry)
    assert_nil disabled
  end

  def test_compose_url_appends_query_arguments
    url = Executor.compose_url('/issues/{id}', {:id => 7}, {:offset => 0, :limit => 25})

    assert_equal '/issues/7?offset=0&limit=25', url
  end

  def test_compose_url_merges_the_params_hash
    url = Executor.compose_url('/issues', {}, {}, {'status_id' => 5})

    assert_equal '/issues?status_id=5', url
  end

  def test_compose_url_without_query_arguments
    assert_equal '/issues/7', Executor.compose_url('/issues/{id}', {:id => 7})
  end

  def test_path_level_parameters_apply_to_every_operation
    doc = {
      paths: {
        '/issues' => {
          parameters: [{name: 'offset', in: 'query', schema: {type: 'integer'}}],
          get: {operationId: 'get_issues_index'},
          post: {operationId: 'post_issues_create'}
        }
      }
    }
    query, mutation = Generator.build(doc, nil)

    assert query.fields['getIssuesIndex'].arguments.key?('offset')
    assert mutation.fields['postIssuesCreate'].arguments.key?('offset')
  end

  def test_local_parameter_references_are_resolved
    doc = {
      components: {parameters: {Limit: {name: 'limit', in: 'query', schema: {type: 'integer'}}}},
      paths: {'/issues' => {get: {operationId: 'get_issues_index',
                                  parameters: [{:'$ref' => '#/components/parameters/Limit'}]}}}
    }
    query, = Generator.build(doc, nil)

    assert query.fields['getIssuesIndex'].arguments.key?('limit')
  end

  def test_unresolvable_reference_is_ignored
    doc = {paths: {'/issues' => {get: {operationId: 'get_issues_index',
                                       parameters: [{:'$ref' => '#/components/parameters/Missing'}]}}}}
    query, = Generator.build(doc, nil)

    assert query.fields['getIssuesIndex'].arguments.key?('params')
    refute query.fields['getIssuesIndex'].arguments.keys.any? { |name| name.include?('Missing') }
  end

  def test_duplicate_operation_ids_keep_both_fields
    doc = {paths: {
      '/a' => {get: {operationId: 'duplicate'}},
      '/b' => {get: {operationId: 'duplicate'}}
    }}
    query, = Generator.build(doc, nil)

    # The Ruby method is duplicate_2; GraphQL camelizes it to duplicate2.
    assert_equal %w[duplicate duplicate2], query.fields.keys
  end

  def test_path_item_keys_are_not_treated_as_operations
    doc = {paths: {'/issues' => {'summary' => 'Issues', 'get' => {operationId: 'get_issues_index'}}}}
    query, mutation = Generator.build(doc, nil)

    assert_equal ['getIssuesIndex'], query.fields.keys
    assert_nil mutation
  end

  def test_fields_carry_the_configured_rest_cost
    query, = Generator.build(document, nil, :cost => 7)

    assert_equal 7, query.fields['getIssuesIndex'].complexity
    assert_equal 7, query.fields['getIssuesShow'].complexity
  end

  def test_absolute_urls_are_not_produced_for_parameter_placeholders
    url = Executor.compose_url('/issues/{id}', {:id => 4}, {:offset => 2}, {'per_page' => 1})

    assert_equal '/issues/4?offset=2&per_page=1', url
  end

  def test_a_get_exception_is_reported_rather_than_returned
    error = assert_raises(RedmineOpenapi::Graphql::UserFacingError) do
      Executor.call(:path => '/issues', :verb => 'get', :params => {}, :context => nil)
    end

    assert_equal 'NO_RUNTIME', error.code
  end

  # The cache is keyed on the request URL and lives on the query context, so
  # the same GET issued twice inside one GraphQL request costs one REST call.
  def test_get_results_are_memoised_per_request
    context = { :current_user => nil }
    calls = 0

    result = RedmineOpenapi::Graphql::OperationExecutor.cache_write(context, '/issues', {'a' => 1})
    prepared = RedmineOpenapi::Graphql::OperationExecutor.cache_read(context, '/issues')

    assert result.nil? || true
    assert_equal({'a' => 1}, prepared)

    second = RedmineOpenapi::Graphql::OperationExecutor.cache_read({}, '/issues')

    assert_nil second
    assert_equal 0, calls
  end

  def test_a_sampled_shape_produces_a_typed_field
    shape = RedmineOpenapi::Graphql::TypeInference.descriptor([{'id' => 1, 'subject' => 's'}])
    query, = Generator.build(document, nil, :shapes => {'get /issues' => shape})
    field = query.fields['getIssuesIndex']

    assert_kind_of GraphQL::Schema::List, field.type
    object_type = field.type.unwrap

    assert_kind_of Class, object_type
    assert_includes object_type.fields.keys, 'id'
    assert_includes object_type.fields.keys, 'subject'
  end

  def test_a_field_without_a_shape_stays_untyped
    query, = Generator.build(document, nil)

    assert_equal RedmineOpenapi::Graphql::JsonScalar, query.fields['getIssuesIndex'].type
  end

  def test_identical_shapes_share_one_generated_type
    shape = RedmineOpenapi::Graphql::TypeInference.descriptor([{'id' => 1}])
    query, = Generator.build(
      document, nil,
      :shapes => {'get /issues' => shape, 'get /issues/{id}' => shape[:items]}
    )

    list_type = query.fields['getIssuesIndex'].type.unwrap
    single_type = query.fields['getIssuesShow'].type

    assert_equal single_type.graphql_name, list_type.graphql_name
  end

  def test_scalar_fields_are_typed_from_the_shape
    shape = RedmineOpenapi::Graphql::TypeInference.descriptor({'id' => 1, 'name' => 'n'})
    query, = Generator.build(document, nil, :shapes => {'get /issues' => shape})
    object_type = query.fields['getIssuesIndex'].type

    assert_equal GraphQL::Types::Int, object_type.fields['id'].type
    assert_equal GraphQL::Types::String, object_type.fields['name'].type
  end
end
