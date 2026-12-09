require File.expand_path('../../test_helper', __dir__)

# Runs inside the host application because it inspects the real schema the
# plugin exposes. Skipped when the graphql gem is not installed.
class RedmineOpenapiGraphqlSchemaTest < RedmineOpenapi::TestCase
  BUILT_IN_TYPES = %w[
    Query Mutation JSON ID String Int Float Boolean
  ].freeze
  INTROSPECTION_PREFIX = '__'

  def setup
    super
    skip 'graphql gem is not installed' unless defined?(GraphQL::Schema)
    skip 'schema is not available' unless RedmineOpenapiSchema.available?
  end

  def query_field_names
    RedmineOpenapiSchema.query.fields.keys
  end

  def mutation_field_names
    return [] unless RedmineOpenapiSchema.mutation

    RedmineOpenapiSchema.mutation.fields.keys
  end

  def test_query_root_is_generated_from_the_document
    assert RedmineOpenapiSchema.query_field_count.positive?,
           'no query fields were generated from the OpenAPI document'
  end

  # Fields contributed through the registry are the documented exception: a
  # plugin may add a field the document cannot describe.
  def test_every_generated_query_field_comes_from_a_get_operation
    generated = query_field_names.reject do |name|
      RedmineOpenapi::Graphql::Registry.query_fields.keys.map(&:to_s).include?(name)
    end

    refute_empty generated
    generated.each do |name|
      assert name.downcase.start_with?('get'),
             "#{name} was not derived from a GET operation"
    end
  end

  # Every type must come from the document, and none may be a hand-written
  # model type. Generated types are named "Generated<digest>".
  def test_no_hand_written_model_types_are_declared
    declared = RedmineOpenapiSchema.types.keys.reject do |name|
      BUILT_IN_TYPES.include?(name) || name.start_with?(INTROSPECTION_PREFIX) || name.start_with?('Generated')
    end

    assert_empty declared, "the plugin still declares types: #{declared.inspect}"
  end

  def test_generated_type_names_are_readable
    generated = RedmineOpenapiSchema.types.keys.select { |name| name.start_with?('Generated') }

    refute_empty generated
    generated.each do |name|
      rest = name.sub('\AGenerated', '')
      refute_empty rest
      assert_match(/\A[A-Za-z0-9]+\z/, rest, "#{name} is not a readable type name")
      assert_operator rest[0], :>=, 'A', "#{name} does not start with a capital"
      assert_operator rest[0], :<=, 'Z', "#{name} does not start with a capital"
    end
  end

  def test_schema_defines_no_connection_types_of_its_own
    declared = RedmineOpenapiSchema.types.keys.select do |name|
      name.end_with?('Connection') || name.end_with?('Edge')
    end

    assert_empty declared
  end

  def test_mutations_follow_the_plugin_setting
    enabled = RedmineOpenapi::Graphql::SchemaDefinition.mutations_enabled?

    if enabled
      refute_empty mutation_field_names
    else
      assert_empty mutation_field_names
    end
  end

  def test_mutations_setting_reader
    previous = Setting.plugin_redmine_openapi
    Setting.plugin_redmine_openapi = (previous || {}).merge('graphql_enable_mutations' => '0')
    refute RedmineOpenapi::Graphql::SchemaDefinition.mutations_enabled?

    Setting.plugin_redmine_openapi = (previous || {}).merge('graphql_enable_mutations' => '1')
    assert RedmineOpenapi::Graphql::SchemaDefinition.mutations_enabled?
  ensure
    Setting.plugin_redmine_openapi = previous
  end

  def test_extension_registry_can_add_a_query_field
    registry = RedmineOpenapi::Graphql::Registry.instance
    registry.register_query_field(:redmineOpenapiTestField) do |query_type|
      query_type.field :redmineOpenapiTestField, String, null: false
      query_type.define_method(:redmineOpenapiTestField) { 'ok' }
    end

    assert_includes query_field_names, 'redmineOpenapiTestField'
  end

  def test_errors_have_a_stable_code
    assert_equal 'FORBIDDEN', RedmineOpenapi::Graphql::ForbiddenError.new.code
    assert_equal 'NOT_FOUND', RedmineOpenapi::Graphql::NotFoundError.new.code
    assert_equal 'UNAUTHENTICATED', RedmineOpenapi::Graphql::AuthenticationError.new.code
  end

  def test_schema_definition_document_builds
    sdl = RedmineOpenapiSchema.to_definition

    assert_includes sdl, 'type Query'
    assert_includes sdl, 'scalar JSON'
    refute_includes sdl, 'type Issue '
  end
end
