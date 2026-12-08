require 'minitest/autorun'
require File.expand_path('../../../lib/redmine_openapi/api_capability', __dir__)

class RedmineOpenapiApiCapabilityTest < Minitest::Test
  Capability = RedmineOpenapi::ApiCapability

  def test_plain_controller_name
    assert_equal 'IssuesController', Capability.controller_class_name('issues')
  end

  def test_namespaced_controller_name
    assert_equal 'Admin::UsersController', Capability.controller_class_name('admin/users')
  end

  def test_multi_word_controller_name
    assert_equal 'IssueStatusesController', Capability.controller_class_name('issue_statuses')
  end

  def test_backend_controller_name
    assert_equal 'RequestForbiddenController', Capability.controller_class_name('request_forbidden')
  end

  def test_unknown_controller_is_not_capable
    refute Capability.capable?('definitely/not_here', 'index')
  end

  def test_empty_controller_is_not_capable
    refute Capability.capable?('', 'index')
  end

  def test_the_cache_is_reused_for_one_controller
    cache = {}
    Capability.capable?('missing_controller', 'index', cache)

    assert cache.key?('missing_controller')
  end

  def test_callable_delegates_to_capable
    callable = Capability.callable({})

    refute callable.call('missing_controller', 'index')
  end
end
