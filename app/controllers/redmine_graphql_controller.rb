class RedmineGraphqlController < ApplicationController
  API_DOCS_PERMISSION = :view_api_documentation

  # Browser requests keep CSRF protection; API clients authenticate with a key
  # or an Authorization header and cannot carry a Rails CSRF token.
  skip_before_action :verify_authenticity_token, only: [:execute], if: :api_client_request?
  accept_api_auth :execute
  before_action :check_graphql_access

  def execute
    unless RedmineOpenapiSchema.available?
      return render json: {errors: [{message: 'GraphQL support is not installed. Run bundle install.'}]},
                    status: :service_unavailable
    end

    variables = prepare_variables(params[:variables])
    result = RedmineOpenapiSchema.execute(
      params[:query],
      variables: variables,
      context: {current_user: User.current, cookie: session_cookie},
      operation_name: params[:operationName]
    )
    render json: result
  rescue JSON::ParserError
    render json: {errors: [{message: 'The variables parameter is not valid JSON', extensions: {code: 'BAD_VARIABLES'}}]},
           status: :bad_request
  rescue StandardError => e
    Rails.logger.error("redmine_openapi GraphQL error: #{e.class}: #{e.message}")
    render json: {errors: [{message: 'Internal server error', extensions: {code: 'INTERNAL'}}]},
           status: :internal_server_error
  end

  def graphiql
    @mutations_enabled = mutations_available?
    render layout: 'base'
  end

  private

  def plugin_settings
    @plugin_settings ||=
      begin
        defaults = (Redmine::Plugin.find(:redmine_openapi).settings || {})[:default] || {}
        defaults.merge(Setting.plugin_redmine_openapi || {})
      rescue StandardError
        Setting.plugin_redmine_openapi || {}
      end
  end

  def mutations_available?
    return false unless RedmineOpenapiSchema.available?
    return false unless RedmineOpenapiSchema.respond_to?(:mutation)

    !RedmineOpenapiSchema.mutation.nil?
  rescue StandardError
    false
  end

  def check_graphql_access
    return render_404 unless plugin_settings['enable_graphql'].to_s == '1'

    if plugin_settings['require_login'].to_s == '1' && !require_login
      return false
    end

    return true if User.current.allowed_to_globally?(API_DOCS_PERMISSION)

    deny_access
  end

  # Forwarded to the internal request so the route's own authorization sees the
  # signed-in user even when the REST API is disabled.
  def session_cookie
    request.headers['Cookie'].presence || request.env['HTTP_COOKIE'].presence
  rescue StandardError
    nil
  end

  def api_client_request?
    api_key_from_request.present? || request.authorization.present?
  end

  def prepare_variables(variables_param)
    case variables_param
    when String
      variables_param.present? ? JSON.parse(variables_param) : {}
    when Hash
      variables_param
    when ActionController::Parameters
      variables_param.to_unsafe_hash
    else
      {}
    end
  end
end
