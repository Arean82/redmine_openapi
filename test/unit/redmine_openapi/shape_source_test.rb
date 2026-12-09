require 'minitest/autorun'
require 'tmpdir'
require File.expand_path('../../../lib/redmine_openapi/graphql/type_inference', __dir__)
require File.expand_path('../../../lib/redmine_openapi/graphql/shape_source', __dir__)

class RedmineOpenapiShapeSourceTest < Minitest::Test
  Shapes = RedmineOpenapi::Graphql::ShapeSource

  def document
    {
      paths: {
        '/issues' => {
          get: {operationId: 'get_issues_index'},
          post: {operationId: 'post_issues_create'}
        },
        '/issues/{id}' => {
          get: {operationId: 'get_issues_show'},
          delete: {operationId: 'delete_issues_destroy'}
        },
        '/projects' => {get: {operationId: 'get_projects_index'}}
      }
    }
  end

  def sampler(responses)
    lambda do |path|
      responses[path]
    end
  end

  def sampled
    @sampled ||= Shapes.sample(
      document,
      sampler(
        '/issues' => [{'id' => 1, 'subject' => 's'}],
        '/projects' => [{'id' => 2, 'name' => 'p'}]
      )
    )
  end

  def test_collection_shapes_are_recorded
    assert_equal :array, sampled['get /issues'][:kind]
    assert_equal %w[id subject], sampled['get /issues'][:items][:fields].keys.sort
  end

  def test_member_operations_reuse_the_collection_element_type
    assert_equal sampled['get /issues'][:items], sampled['get /issues/{id}']
  end

  def test_write_operations_reuse_the_collection_element_type
    assert_equal sampled['get /issues'][:items], sampled['post /issues']
  end

  def test_delete_is_not_typed_as_the_resource
    assert_nil sampled['delete /issues/{id}']
  end

  def test_an_unavailable_endpoint_yields_no_shape
    shapes = Shapes.sample(document, sampler({}))

    assert_empty shapes
  end

  def test_a_non_json_payload_is_ignored
    shapes = Shapes.sample(document, sampler('/issues' => '<html></html>'))

    assert_empty shapes
  end

  def test_a_failing_sampler_is_skipped
    failing = lambda { |_path| raise 'boom' }
    shapes = Shapes.sample(document, failing)

    assert_empty shapes
  end

  def test_sampling_is_capped
    paths = {}
    500.times { |index| paths["/r#{index}"] = {get: {operationId: "get_r#{index}"}} }
    calls = 0
    counting = lambda do |_path|
      calls += 1
      [{'id' => 1}]
    end

    Shapes.sample({paths: paths}, counting)

    assert_operator calls, :<=, Shapes::MAX_SAMPLES
  end

  def test_shapes_survive_a_cache_round_trip
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'shapes.json')
      Shapes.shapes(document, :sampler => sampler('/issues' => [{'id' => 1}]), :cache_path => path, :fingerprint => 'f1')
      cached = Shapes.shapes({paths: {}}, :cache_path => path, :fingerprint => 'f1')

      assert cached.key?('get /issues')
      assert_equal :array, cached['get /issues'][:kind]
    end
  end

  def test_a_different_fingerprint_resamples
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'shapes.json')
      Shapes.shapes(document, :sampler => sampler('/issues' => [{'id' => 1}]), :cache_path => path, :fingerprint => 'f1')
      resampled = Shapes.shapes(document, :sampler => sampler('/issues' => [{'id' => 1, 'x' => 2}]), :cache_path => path, :fingerprint => 'f2')

      assert_equal %w[id x], resampled['get /issues'][:items][:fields].keys.sort
    end
  end

  def test_a_corrupt_cache_is_ignored
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'shapes.json')
      File.write(path, 'not json')
      shapes = Shapes.shapes(document, :sampler => sampler('/issues' => [{'id' => 1}]), :cache_path => path, :fingerprint => 'f1')

      assert shapes.key?('get /issues')
    end
  end

  def test_member_endpoints_are_sampled_with_a_real_id
    requested = []
    tracking = lambda do |path|
      requested << path
      case path
      when '/issues' then [{'id' => 42, 'subject' => 's'}]
      when '/issues/42' then {'id' => 42, 'subject' => 's', 'description' => 'd'}
      end
    end

    shapes = Shapes.sample(document, tracking)

    assert_includes requested, '/issues/42'
    assert_equal %w[description id subject], shapes['get /issues/{id}'][:fields].keys.sort
  end

  def test_the_member_response_keeps_its_own_shape
    tracking = lambda do |path|
      case path
      when '/issues' then [{'id' => 7, 'subject' => 's'}]
      when '/issues/7' then {'id' => 7, 'subject' => 's', 'extra' => true}
      end
    end

    shapes = Shapes.sample(document, tracking)

    # A list and a single record genuinely differ; the list keeps what it sends.
    assert_includes shapes['get /issues/{id}'][:fields].keys, 'extra'
    refute_includes shapes['get /issues'][:items][:fields].keys, 'extra'
  end

  def test_member_sampling_is_skipped_without_an_id
    requested = []
    tracking = lambda do |path|
      requested << path
      [{'subject' => 'no id here'}]
    end

    Shapes.sample(document, tracking)

    refute requested.any? { |path| path.start_with?('/issues/') }
  end

  def test_nested_endpoints_borrow_an_id_from_their_collection
    doc = {paths: {
      '/projects' => {get: {operationId: 'get_projects_index'}},
      '/projects/{project_id}/budget' => {get: {operationId: 'get_project_budget'}}
    }}
    requested = []
    tracking = lambda do |path|
      requested << path
      case path
      when '/projects' then [{'id' => 5, 'name' => 'p'}]
      when '/projects/5/budget' then {'total' => 10}
      end
    end

    shapes = Shapes.sample(doc, tracking)

    assert_includes requested, '/projects/5/budget'
    assert_equal :object, shapes['get /projects/{project_id}/budget'][:kind]
  end

  def test_a_nested_endpoint_without_a_matching_collection_is_skipped
    doc = {paths: {'/widgets/{widget_id}' => {get: {operationId: 'get_widget'}}}}
    requested = []
    tracking = lambda do |path|
      requested << path
      {'id' => 1}
    end

    Shapes.sample(doc, tracking)

    assert_empty requested
  end

  def test_an_empty_result_is_not_cached
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'shapes.json')
      Shapes.shapes(document, :sampler => sampler({}), :cache_path => path, :fingerprint => 'f1')

      refute File.exist?(path), 'an empty sample must not be cached'
    end
  end

  def test_an_empty_cache_file_is_ignored
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'shapes.json')
      File.write(path, JSON.generate('fingerprint' => 'f1', 'shapes' => {}))
      shapes = Shapes.shapes(document, :sampler => sampler('/issues' => [{'id' => 1}]),
                             :cache_path => path, :fingerprint => 'f1')

      assert shapes.key?('get /issues')
    end
  end

  # Redmine needs an explicit format to treat the request as an API request.
  # A custom sampler receives the logical path; the transport adds the format.
  def test_the_sampled_path_carries_the_json_format
    assert_equal '/issues.json', Shapes.sampling_path('/issues')
    assert_equal '/issues/1.json', Shapes.sampling_path('/issues/1')
    assert_equal '/issues.json', Shapes.sampling_path('/issues.json')
    assert_equal '', Shapes.sampling_path('')
  end

  def test_the_sampling_key_comes_from_the_environment
    previous = ENV[Shapes::ENV_KEY]
    ENV[Shapes::ENV_KEY] = 'env-key'
    Shapes.reset_sampling_key!

    assert_equal 'env-key', Shapes.sampling_api_key
  ensure
    ENV[Shapes::ENV_KEY] = previous
    Shapes.reset_sampling_key!
  end

  def test_no_sampling_key_means_anonymous_sampling
    previous = ENV[Shapes::ENV_KEY]
    ENV.delete(Shapes::ENV_KEY)
    Shapes.reset_sampling_key!

    assert_nil Shapes.sampling_api_key
  ensure
    ENV[Shapes::ENV_KEY] = previous
    Shapes.reset_sampling_key!
  end
end
