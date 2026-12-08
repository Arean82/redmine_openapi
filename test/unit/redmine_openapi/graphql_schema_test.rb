require File.expand_path('../../test_helper', __dir__)

# Runs inside the host application because it inspects the real schema the
# plugin exposes. Skipped when the graphql gem is not installed.
class RedmineOpenapiGraphqlSchemaTest < RedmineOpenapi::TestCase
  def setup
    super
    skip 'graphql gem is not installed' unless defined?(GraphQL::Schema)
    skip 'schema is not available' unless RedmineOpenapiSchema.available?
  end

  def query_field_names
    RedmineOpenapiSchema.query.fields.keys
  end

  def mutation_field_names
    return [] unless RedmineOpenapiSchema.respond_to?(:mutation) && RedmineOpenapiSchema.mutation

    RedmineOpenapiSchema.mutation.fields.keys
  end

  def test_query_root_has_the_core_fields
    %w[currentUser projects issues issue project].each do |name|
      assert_includes query_field_names, name
    end
  end

  def test_single_record_lookups_exist
    issue_field = RedmineOpenapiSchema.query.fields['issue']
    project_field = RedmineOpenapiSchema.query.fields['project']

    assert issue_field.arguments.key?('id')
    assert project_field.arguments.key?('id')
    assert project_field.arguments.key?('identifier')
  end

  def test_list_fields_are_paginated_connections
    assert_includes RedmineOpenapiSchema.types.keys, 'IssueConnection'
    assert_includes RedmineOpenapiSchema.types.keys, 'ProjectConnection'
    assert_includes RedmineOpenapiSchema.types.keys, 'PageInfo'
  end

  def test_types_are_not_truncated
    issue_fields = RedmineOpenapiSchema.types['Issue'].fields.keys

    %w[createdOn updatedOn tracker author assignedTo project status].each do |name|
      assert_includes issue_fields, name
    end
  end

  def test_user_private_fields_are_nullable
    user = RedmineOpenapiSchema.types['User']

    refute user.fields['mail'].type.non_null?
    refute user.fields['admin'].type.non_null?
  end

  def test_mutations_are_opt_in
    enabled = %w[1 yes true].include?(Setting.plugin_redmine_openapi.to_h['graphql_enable_mutations'].to_s)

    if enabled
      refute_empty mutation_field_names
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
    error = RedmineOpenapi::Graphql::ForbiddenError.new

    assert_equal 'FORBIDDEN', error.code
    assert_equal 'NOT_FOUND', RedmineOpenapi::Graphql::NotFoundError.new.code
    assert_equal 'UNAUTHENTICATED', RedmineOpenapi::Graphql::AuthenticationError.new.code
  end

  def test_schema_definition_document_builds
    sdl = RedmineOpenapiSchema.to_definition

    assert_includes sdl, 'type Query'
    assert_includes sdl, 'type Issue'
  end
end
