require File.expand_path('../../test_helper', __FILE__)

class RedmineGraphqlControllerTest < RedmineOpenapi::IntegrationTest
  def setup
    super
    Setting.plugin_redmine_openapi = {
      'ui_engine' => 'swagger',
      'base_path' => 'openapi',
      'spec_version' => '3.1.0',
      'include_plugins' => '1',
      'enable_graphql' => '1',
      'require_login' => '1'
    }
  end

  def teardown
    Setting.plugin_redmine_openapi = {}
    super
  end

  def test_graphql_requires_login
    post '/graphql', params: {query: '{ currentUser { id } }'}

    assert_response :redirect
  end

  def test_admin_can_execute_query
    log_user('admin', 'admin')
    post '/graphql', params: {query: '{ currentUser { id login admin } }'}

    assert_response :success
    body = JSON.parse(response.body)

    assert_nil body['errors']
    assert body['data']['currentUser']
  end

  def test_user_with_granted_permission_can_execute_query
    grant_api_documentation_permission
    log_user('jsmith', 'jsmith')
    post '/graphql', params: {query: '{ currentUser { id login } }'}

    assert_response :success
    body = JSON.parse(response.body)

    assert_nil body['errors']
    assert_equal 'jsmith', body['data']['currentUser']['login']
  end

  def test_user_without_permission_is_forbidden
    log_user('jsmith', 'jsmith')
    post '/graphql', params: {query: '{ currentUser { id } }'}

    assert_response :forbidden
  end
end
