require 'minitest/autorun'
require File.expand_path('../../../lib/redmine_openapi/route_path', __dir__)

class RedmineOpenapiRoutePathTest < Minitest::Test
  RoutePath = RedmineOpenapi::RoutePath

  def test_strips_format_suffix
    assert_equal ['/issues'], RoutePath.templates('/issues(.:format)')
  end

  def test_converts_dynamic_segments
    assert_equal ['/issues/{id}'], RoutePath.templates('/issues/:id(.:format)')
  end

  def test_expands_optional_segment
    assert_equal(
      ['/attachments/thumbnail/{id}', '/attachments/thumbnail/{id}/{size}'],
      RoutePath.templates('/attachments/thumbnail/:id(/:size)(.:format)')
    )
  end

  def test_converts_glob_segment
    assert_equal(
      [
        '/projects/{id}/repository/{repository_id}/show',
        '/projects/{id}/repository/{repository_id}/show/{path}'
      ],
      RoutePath.templates('/projects/:id/repository/:repository_id/show(/*path)(.:format)')
    )
  end

  def test_root_path
    assert_equal ['/'], RoutePath.templates('/')
  end

  def test_templates_are_valid_openapi_paths
    RoutePath.templates('/projects/:id/repository/:repository_id/revisions/:rev(.:format)').each do |template|
      assert template.start_with?('/')
      refute_includes template, '('
      refute_includes template, ')'
      refute_includes template, ':'
      refute_includes template, '*'
    end
  end

  def test_parameter_names
    assert_equal %w[id repo rev], RoutePath.parameter_names('/projects/{id}/repository/{repo}/revisions/{rev}')
  end

  def test_parameter_names_are_unique
    assert_equal ['a'], RoutePath.parameter_names('/{a}/{a}')
  end

  def test_operation_ids_are_unique
    registry = {}
    ids = [
      RoutePath.operation_id('get', 'attachments', 'download', registry),
      RoutePath.operation_id('get', 'attachments', 'download', registry),
      RoutePath.operation_id('get', 'attachments', 'download', registry)
    ]

    assert_equal %w[get_attachments_download get_attachments_download_1 get_attachments_download_2], ids
  end

  def test_operation_id_sanitizes_namespaced_controller
    assert_equal(
      'get_redmine_wktime_wkorderentity_index',
      RoutePath.operation_id('get', 'redmine_wktime/wkorderentity', 'index')
    )
  end
end
