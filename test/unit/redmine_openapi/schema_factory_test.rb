require 'minitest/autorun'

begin
  require 'graphql'
rescue LoadError
  puts 'graphql gem is not installed; skipping SchemaFactory tests'
  exit 0
end

require File.expand_path('../../../lib/redmine_openapi/graphql/user_facing_error', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/json_scalar', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/registry', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/schema_definition', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/spec_source', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/type_inference', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/shape_source', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/spec_generator', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/schema_factory', __dir__)

# The schema must follow the settings, not the boot state: changing a setting
# has to take effect on the next request without restarting the application.
class RedmineOpenapiSchemaFactoryTest < Minitest::Test
  Factory = RedmineOpenapi::Graphql::SchemaFactory
  Definition = RedmineOpenapi::Graphql::SchemaDefinition
  Source = RedmineOpenapi::Graphql::SpecSource
  Registry = RedmineOpenapi::Graphql::Registry

  # A module-level override, so the stubbed reader can reach it without
  # depending on the test instance.
  class << self
    attr_accessor :settings_override
  end

  def setup
    self.class.settings_override = {}
    @original = Definition.method(:plugin_settings)
    Definition.singleton_class.send(:define_method, :plugin_settings) do
      RedmineOpenapiSchemaFactoryTest.settings_override || {}
    end

    Source.document = {
      :paths => {
        '/issues' => {
          :get => {:operationId => 'get_issues_index'},
          :post => {:operationId => 'post_issues_create'}
        }
      }
    }
    Source.instance_variable_set(:@shapes, {})
    Registry.reset!
  end

  def teardown
    Definition.singleton_class.send(:define_method, :plugin_settings, @original)
    Registry.reset!
  end

  def stub_settings(hash)
    self.class.settings_override = hash
  end

  def test_mutations_are_built_when_enabled
    stub_settings('graphql_enable_mutations' => '1')

    refute_nil Factory.build.mutation
  end

  def test_mutations_disappear_when_disabled
    stub_settings('graphql_enable_mutations' => '0')

    assert_nil Factory.build.mutation
  end

  def test_the_signature_changes_when_a_setting_changes
    stub_settings('graphql_max_depth' => '5')
    first = Factory.signature

    stub_settings('graphql_max_depth' => '9')

    refute_equal first, Factory.signature
  end

  def test_the_signature_changes_when_the_registry_changes
    first = Factory.signature
    Registry.instance.register_query_field(:probe) { |_type| nil }

    refute_equal first, Factory.signature
  end

  def test_depth_is_applied_from_the_settings
    stub_settings('graphql_max_depth' => '3')

    assert_equal 3, Factory.build.max_depth
  end

  def test_complexity_is_applied_from_the_settings
    stub_settings('graphql_max_complexity' => '77')

    assert_equal 77, Factory.build.max_complexity
  end

  def test_fields_are_typed_when_shapes_exist
    stub_settings({})
    Source.instance_variable_set(
      :@shapes,
      'get /issues' => RedmineOpenapi::Graphql::TypeInference.descriptor([{'id' => 1}])
    )

    field = Factory.build.query.fields['getIssuesIndex']

    assert_kind_of GraphQL::Schema::List, field.type
  end

  def test_fields_fall_back_to_json_when_no_shape_exists
    stub_settings({})

    field = Factory.build.query.fields['getIssuesIndex']

    assert_equal RedmineOpenapi::Graphql::JsonScalar, field.type
  end
end
