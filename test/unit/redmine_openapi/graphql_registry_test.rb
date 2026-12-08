require 'minitest/autorun'
require File.expand_path('../../../lib/redmine_openapi/graphql/registry', __dir__)

class RedmineOpenapiGraphqlRegistryTest < Minitest::Test
  Registry = RedmineOpenapi::Graphql::Registry

  def setup
    Registry.reset!
  end

  def test_starts_empty
    assert Registry.instance.empty?
    assert_equal({}, Registry.query_fields)
    assert_equal({}, Registry.mutation_fields)
    assert_equal({}, Registry.types)
  end

  def test_register_query_field
    block = proc { |_type| :called }

    Registry.register_query_field(:open_risks, &block)

    assert_equal [:open_risks], Registry.query_fields.keys
    assert_equal block, Registry.query_fields[:open_risks]
    refute Registry.instance.empty?
  end

  def test_register_mutation_field
    Registry.register_mutation_field(:close_risk) { |_type| :called }

    assert_equal [:close_risk], Registry.mutation_fields.keys
  end

  def test_register_type
    klass = Class.new
    def klass.graphql_name
      'Risk'
    end

    Registry.register_type(klass)

    assert_equal({ 'Risk' => klass }, Registry.types)
  end

  def test_register_type_leaves_classes_without_graphql_name_alone
    klass = Class.new
    name = Registry.register_type(klass)

    assert_equal klass.to_s, name
  end

  def test_names_are_normalised_to_symbols
    Registry.register_query_field('open_risks') { |_t| nil }

    assert_equal [:open_risks], Registry.query_fields.keys
  end

  # The schema applies a name once, so replacing the block later would never
  # take effect. The first registration is kept.
  def test_registering_the_same_name_keeps_the_first_block
    first = proc { |_t| :first }
    second = proc { |_t| :second }

    Registry.register_query_field(:field, &first)
    revision = Registry.revision
    Registry.register_query_field(:field, &second)

    assert_equal first, Registry.query_fields[:field]
    assert_equal revision, Registry.revision
  end

  def test_requires_a_name
    error = assert_raises(ArgumentError) { Registry.register_query_field(nil) { |_t| nil } }
    assert_includes error.message, 'name'
  end

  def test_requires_a_block
    error = assert_raises(ArgumentError) { Registry.register_query_field(:no_block) }
    assert_includes error.message, 'block'
  end

  def test_requires_a_type
    assert_raises(ArgumentError) { Registry.register_type(nil) }
  end

  def test_reset_clears_registrations
    Registry.register_query_field(:open_risks) { |_t| nil }
    Registry.reset!

    assert Registry.instance.empty?
  end

  def test_registration_does_not_raise_when_no_schema_is_defined
    refute Object.const_defined?(:RedmineOpenapiSchema)

    Registry.register_query_field(:open_risks) { |_t| nil }

    refute Registry.instance.empty?
  end

  def test_a_failing_schema_does_not_break_registration
    owner = Module.new do
      def self.apply_extensions!
        raise 'owner exploded'
      end
    end
    Object.const_set(:RedmineOpenapiSchema, owner)

    _out, err = capture_io do
      Registry.register_query_field(:open_risks) { |_t| nil }
    end

    assert_includes err, 'could not apply GraphQL extension'
  ensure
    Object.send(:remove_const, :RedmineOpenapiSchema) if Object.const_defined?(:RedmineOpenapiSchema)
  end
end
