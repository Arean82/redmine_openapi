begin
  require 'rack/utils'
rescue LoadError
  # Rack is always present inside Rails; the guard keeps the library loadable
  # in a bare Ruby process where only the unit tests run.
end

module RedmineOpenapi
  module Graphql
    # Executes the REST endpoint behind a generated field.
    #
    # The GraphQL layer is a facade: it holds no model logic of its own, it
    # calls the same Rails route the OpenAPI document describes.
    module OperationExecutor
      module_function

      # Replaces {name} segments without a regular expression.
      def expand(path, params)
        out = +''
        index = 0

        while index < path.length
          char = path[index]
          if char == '{'
            closing = path.index('}', index + 1)
            break if closing.nil?

            name = path[(index + 1)...closing].to_s
            out << params[name.to_sym].to_s
            index = closing + 1
          else
            out << char
            index += 1
          end
        end

        out
      end

      # Builds the request target: path parameters expanded, query arguments
      # and the generic params hash appended as a query string.
      def compose_url(path, params, query = {}, extra = nil)
        params = params.to_h
        url = json_format(expand(path, params))

        append_query(url, merge_hashes(query, extra))
      end

      # Redmine only treats a request as an API request when the format is
      # explicit (`api_request?` reads params[:format]). Without it, actions
      # guarded by `require_admin_or_api_request` answer 406. The extension is
      # added here, so no route in the document has to carry it.
      def json_format(path)
        text = path.to_s
        return text if text.empty?

        last = text.rindex('/')
        segment = last.nil? ? text : text[(last + 1)..].to_s
        return text if segment.include?('.')

        "#{text}.json"
      end

      def call(path:, verb:, params:, context:, query: {})
        unless defined?(::Rails) && ::Rails.respond_to?(:application)
          raise RedmineOpenapi::Graphql::UserFacingError.new(
            'The GraphQL facade needs a running Rails application.', :code => 'NO_RUNTIME'
          )
        end

        params = params.to_h
        body = params.delete(:body)
        extra = params.delete(:params)
        url = compose_url(path, params, query, extra)
        cacheable = verb.to_s.downcase == 'get'
        cached = cacheable ? cache_read(context, url) : nil
        return cached unless cached.nil?

        env = Rack::MockRequest.env_for(
          url,
          :method => verb.to_s.upcase,
          :input => body.nil? ? '' : body.to_s,
          'CONTENT_TYPE' => 'application/json',
          'HTTP_ACCEPT' => 'application/json'
        )
        attach_identity(env, context)

        status, _headers, response = ::Rails.application.call(env)
        payload = read_body(response)
        raise_for_status(status, payload)

        parsed = parse_json(payload)
        result = parsed.nil? ? { 'status' => status, 'body' => payload } : parsed
        cache_write(context, url, result) if cacheable

        result
      rescue RedmineOpenapi::Graphql::UserFacingError
        raise
      rescue StandardError => e
        raise RedmineOpenapi::Graphql::UserFacingError.new(e.message, :code => 'OPERATION_FAILED')
      end

      # An upstream failure is a failure of the field, never data: returning the
      # status as a payload would report a forbidden call as a success.
      def raise_for_status(status, payload)
        code = status.to_i
        return if code >= 200 && code < 300

        message = error_message(payload)

        case code
        when 401
          raise RedmineOpenapi::Graphql::AuthenticationError.new(message || 'This operation requires a signed-in user')
        when 403
          raise RedmineOpenapi::Graphql::ForbiddenError.new(message || 'You are not allowed to perform this operation')
        when 404
          raise RedmineOpenapi::Graphql::NotFoundError.new(message || 'Record not found')
        when 406
          raise RedmineOpenapi::Graphql::UserFacingError.new(
            message || 'The endpoint refused the request format', :code => 'NOT_ACCEPTABLE'
          )
        else
          raise RedmineOpenapi::Graphql::UserFacingError.new(
            message || "The endpoint answered #{code}", :code => "UPSTREAM_#{code}"
          )
        end
      end

      # Redmine renders API errors as {"errors": [...]}; the first message is
      # shown to the caller and nothing else is leaked.
      def error_message(payload)
        parsed = parse_json(payload)
        return nil unless parsed.is_a?(Hash)

        errors = parsed['errors'] || parsed[:errors]
        return nil unless errors.is_a?(Array)

        first = errors.first
        return first if first.is_a?(String)
        return nil unless first.is_a?(Hash)

        (first['message'] || first[:message]).to_s
      end

      # Carries the caller's identity into the internal request so the route's
      # own authorization sees the same user.
      #
      # The session cookie is preferred: it works whether or not the REST API is
      # enabled, and it needs no credential of its own. The API key is the
      # fallback for callers that authenticate with one.
      def attach_identity(env, context)
        return if context.nil?

        cookie = context[:cookie]
        env['HTTP_COOKIE'] = cookie.to_s if cookie.is_a?(String) && !cookie.empty?
        return unless env['HTTP_COOKIE'].nil?

        user = context[:current_user]
        return unless user

        env['HTTP_X_REDMINE_API_KEY'] = user.api_key.to_s if user.respond_to?(:api_key)
      end

      def append_query(url, query)
        return url if query.empty? || !defined?(::Rack::Utils)

        separator = url.include?('?') ? '&' : '?'
        "#{url}#{separator}#{::Rack::Utils.build_nested_query(query)}"
      end

      # Stringifies keys so nested hashes and arrays survive build_nested_query.
      def merge_hashes(first, second)
        merged = {}

        [first, second].each do |hash|
          next unless hash.is_a?(Hash)

          hash.each { |key, value| merged[key.to_s] = value }
        end

        merged
      end

      # Two fields that resolve the same GET URL within one GraphQL request
      # share a single REST call. The cache lives on the query context, so it
      # never outlives the request and can never serve stale data.
      def cache_read(context, url)
        store = cache_store(context)
        return nil if store.nil?

        store[url]
      end

      def cache_write(context, url, value)
        store = cache_store(context)
        return if store.nil?

        store[url] = value
      end

      def cache_store(context)
        return nil if context.nil? || !context.respond_to?(:[]=)

        store = context[:redmine_openapi_responses]
        if store.nil?
          store = {}
          context[:redmine_openapi_responses] = store
        end

        store
      rescue StandardError
        nil
      end

      def read_body(response)
        buffer = +''
        response.each { |chunk| buffer << chunk.to_s }
        buffer
      end

      def parse_json(payload)
        return nil if payload.nil? || payload.strip.empty?

        JSON.parse(payload)
      rescue StandardError
        nil
      end
    end
  end
end
