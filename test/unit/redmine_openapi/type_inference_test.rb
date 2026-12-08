require 'minitest/autorun'
require File.expand_path('../../../lib/redmine_openapi/graphql/type_inference', __dir__)

class RedmineOpenapiTypeInferenceTest < Minitest::Test
  Inference = RedmineOpenapi::Graphql::TypeInference

  def test_scalars
    assert_equal({:kind => :scalar, :type => 'Int'}, Inference.descriptor(1))
    assert_equal({:kind => :scalar, :type => 'Float'}, Inference.descriptor(1.5))
    assert_equal({:kind => :scalar, :type => 'Boolean'}, Inference.descriptor(true))
    assert_equal({:kind => :scalar, :type => 'String'}, Inference.descriptor('x'))
  end

  def test_null_is_untyped
    assert_equal({:kind => :json}, Inference.descriptor(nil))
  end

  def test_object_fields_are_read_from_the_response
    descriptor = Inference.descriptor({'id' => 1, 'subject' => 's'})

    assert_equal :object, descriptor[:kind]
    assert_equal %w[id subject], descriptor[:fields].keys.sort
  end

  def test_empty_object_is_untyped
    assert_equal({:kind => :json}, Inference.descriptor({}))
  end

  def test_array_merges_every_element
    descriptor = Inference.descriptor([{'id' => 1}, {'id' => 2, 'name' => 'n'}])

    assert_equal :array, descriptor[:kind]
    assert_equal %w[id name], descriptor[:items][:fields].keys.sort
  end

  def test_empty_array_is_a_list_of_untyped
    descriptor = Inference.descriptor([])

    assert_equal :array, descriptor[:kind]
    assert_equal :json, descriptor[:items][:kind]
  end

  def test_conflicting_scalars_collapse_to_untyped
    descriptor = Inference.descriptor([{'value' => 1}, {'value' => 'one'}])

    assert_equal :json, descriptor[:items][:fields]['value'][:kind]
  end

  def test_conflicting_kinds_collapse_to_untyped
    descriptor = Inference.descriptor([{'value' => 1}, {'value' => {'a' => 1}}])

    assert_equal :json, descriptor[:items][:fields]['value'][:kind]
  end

  def test_identical_shapes_share_a_signature
    first = Inference.descriptor([{'id' => 1}] * 2)
    second = Inference.descriptor([{'id' => 9}])

    assert_equal Inference.signature(first), Inference.signature(second)
  end

  def test_different_shapes_have_different_signatures
    refute_equal Inference.signature(Inference.descriptor([{'id' => 1}])),
                 Inference.signature(Inference.descriptor([{'id' => 'x'}]))
  end

  def test_merge_prefers_the_wider_shape
    merged = Inference.merge(
      Inference.descriptor({'id' => 1}),
      Inference.descriptor({'id' => 1, 'name' => 'n'})
    )

    assert_equal %w[id name], merged[:fields].keys.sort
  end

  def test_depth_is_bounded
    value = 1
    20.times { |index| value = {"level#{index}" => value} }
    descriptor = Inference.descriptor(value)

    assert_equal :json, deep_kind(descriptor, 12)
  end

  def deep_kind(descriptor, depth)
    current = descriptor
    depth.times do
      return current[:kind] unless current[:kind] == :object

      current = current[:fields].values.first
    end
    current[:kind]
  end
end
