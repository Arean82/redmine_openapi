class RedmineGraphqlController < ApplicationController
  skip_before_action :verify_authenticity_token, only: [:execute]
  accept_api_auth :execute
  before_action :check_graphql_enabled

  def execute
    unless defined?(GraphQL::Schema)
      return render json: { error: 'graphql gem is not installed. Run bundle install.' }, status: :service_unavailable
    end

    variables = prepare_variables(params[:variables])
    result = RedmineOpenapiSchema.execute(
      params[:query],
      variables: variables,
      context: { current_user: User.current },
      operation_name: params[:operationName]
    )
    render json: result
  rescue StandardError => e
    render json: { errors: [{ message: e.message }] }, status: :internal_server_error
  end

  def graphiql
    render layout: 'base'
  end

  private

  def check_graphql_enabled
    cfg = Setting.plugin_redmine_openapi || {}
    return render_404 unless cfg['enable_graphql'].to_s == '1'

    require_login if cfg['require_login'].to_s == '1'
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
