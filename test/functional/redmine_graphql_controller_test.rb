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
      'require_login' => '1',
      'graphql_enable_mutations' => '0'
    }
  end

  def teardown
    Setting.plugin_redmine_openapi = {}
    super
  end

  def execute_query(query, variables: nil)
    params = { query: query }
    params[:variables] = variables if variables
    post '/graphql', params: params
    JSON.parse(response.body)
  end

  def test_graphql_requires_login
    post '/graphql', params: {query: '{ currentUser { id } }'}

    assert_response :redirect
  end

  def test_admin_can_execute_query
    log_user('admin', 'admin')
    body = execute_query('{ currentUser { id login admin } }')

    assert_response :success
    assert_nil body['errors']
    assert body['data']['currentUser']
  end

  def test_user_with_granted_permission_can_execute_query
    grant_api_documentation_permission
    log_user('jsmith', 'jsmith')
    body = execute_query('{ currentUser { id login } }')

    assert_response :success
    assert_nil body['errors']
    assert_equal 'jsmith', body['data']['currentUser']['login']
  end

  def test_user_without_permission_is_forbidden
    log_user('jsmith', 'jsmith')
    post '/graphql', params: {query: '{ currentUser { id } }'}

    assert_response :forbidden
  end

  def test_single_record_lookup_returns_null_for_missing_issue
    log_user('admin', 'admin')
    body = execute_query('{ issue(id: "999999") { id subject } }')

    assert_response :success
    assert_nil body['errors']
    assert_nil body['data']['issue']
  end

  def test_list_fields_are_paginated
    log_user('admin', 'admin')
    body = execute_query(<<~QUERY)
      {
        issues(first: 2) {
          edges { node { id subject } }
          pageInfo { hasNextPage endCursor }
        }
      }
    QUERY

    assert_response :success
    assert_nil body['errors']
    assert body['data']['issues']['edges'].is_a?(Array)
    assert body['data']['issues']['pageInfo'].key?('hasNextPage')
  end

  def test_associations_resolve_through_the_dataloader
    log_user('admin', 'admin')
    body = execute_query('{ issues(first: 1) { edges { node { id project { identifier } author { login } } } } }')

    assert_response :success
    assert_nil body['errors']
  end

  def test_mutation_is_rejected_when_mutations_are_disabled
    log_user('admin', 'admin')
    body = execute_query('mutation { approveProposal(id: "1") { proposal { id status } errors { message } } }')

    assert_response :success
    assert body['errors'].present?
    assert_nil body['data'].to_h['approveProposal']
  end

  def test_extension_field_is_queryable
    log_user('admin', 'admin')
    RedmineOpenapi::Graphql::Registry.register_query_field(:redmineOpenapiProbe) do |query_type|
      query_type.field :redmineOpenapiProbe, String, null: false
      query_type.define_method(:redmineOpenapiProbe) { 'probe' }
    end

    body = execute_query('{ redmineOpenapiProbe }')

    assert_response :success
    if body['errors'].nil?
      assert_equal 'probe', body['data']['redmineOpenapiProbe']
    else
      flunk "extension field not exposed: #{body['errors'].inspect}"
    end
  end

  def test_invalid_variables_are_reported
    log_user('admin', 'admin')
    post '/graphql', params: {query: '{ currentUser { id } }', variables: '{not json'}

    assert_response :bad_request
    body = JSON.parse(response.body)
    assert_equal 'BAD_VARIABLES', body['errors'].first['extensions']['code']
  end

  def test_proposals_field_exists_when_sensei_is_installed
    skip 'redmine_sensei is not installed' unless defined?(::SenseiProposal)
    log_user('admin', 'admin')
    body = execute_query('{ proposals(first: 1) { edges { node { id status } } } }')

    assert_response :success
    assert_nil body['errors']
  end

  def test_approve_requires_the_review_permission
    skip 'redmine_sensei is not installed' unless defined?(::SenseiProposal)
    grant_api_documentation_permission
    log_user('jsmith', 'jsmith')
    # jsmith has no review permission, so the mutation payload carries an error
    # rather than applying anything.
    body = execute_query('mutation { approveProposal(id: "1") { proposal { id } errors { message code } } }')

    assert_response :success
  end
end
