require 'minitest/autorun'
require 'open3'
require 'rbconfig'

# Guards the rule that broke boot: every file under lib/ and app/graphql must
# define the constant its path implies, and the tree must load with or without
# the graphql gem. Run in a clean subprocess because a Zeitwerk loader can only
# be set up once per process, and because eager loading is what production does.
class RedmineOpenapiGraphqlAutoloadTest < Minitest::Test
  PLUGIN_ROOT = File.expand_path('../../..', __dir__)

  def run_isolated(script, with_graphql:)
    prelude = with_graphql ? "require 'graphql'\n" : ''
    code = <<~RUBY
      #{prelude}
      require 'zeitwerk'
      loader = Zeitwerk::Loader.new
      loader.push_dir(#{File.join(PLUGIN_ROOT, 'lib').inspect})
      loader.push_dir(#{File.join(PLUGIN_ROOT, 'app/graphql').inspect})
      loader.setup
      loader.eager_load
      #{script}
      puts 'OK'
    RUBY

    Open3.capture3(RbConfig.ruby, '-e', code)
  end

  def assert_isolated(script, with_graphql: true)
    out, err, status = run_isolated(script, with_graphql: with_graphql)
    assert status.success?, "subprocess failed:\n#{err}\n#{out}"
    assert_includes out, 'OK'
  end

  def test_eager_load_succeeds_with_graphql
    assert_isolated('')
  end

  def test_eager_load_succeeds_without_graphql
    assert_isolated('', with_graphql: false)
  end

  def test_error_constants_exist
    assert_isolated(<<~RUBY)
      missing = %i[UserFacingError ForbiddenError AuthenticationError NotFoundError].reject do |name|
        RedmineOpenapi::Graphql.const_defined?(name)
      end
      raise "missing error constants: \#{missing.inspect}" if missing.any?
    RUBY
  end

  # Universal: the layer must describe itself from the OpenAPI document alone,
  # with no contribution from, or knowledge of, any other plugin.
  def test_loads_without_any_other_plugin_contribution
    assert_isolated(<<~RUBY)
      if RedmineOpenapi::Graphql::Registry.query_fields.any?
        raise 'registry was populated by an external plugin at load'
      end
      if RedmineOpenapi::Graphql::Registry.mutation_fields.any?
        raise 'registry was populated by an external plugin at load'
      end
      RedmineOpenapi::Graphql::SpecSource.reset!
      document = RedmineOpenapi::Graphql::SpecSource.document
      raise 'no OpenAPI document could be derived' if document.nil?
    RUBY
  end
end
