module RedmineOpenapi
  # Decides whether a controller action accepts API key / OAuth authentication.
  #
  # The OpenAPI document uses this to decide whether an operation advertises a
  # request body and a JSON response. The GraphQL layer derives its schema from
  # the same document, so both surfaces describe the same routes the same way.
  module ApiCapability
    module_function

    # Returns a callable(controller, action) for SpecBuilder. The cache is
    # shared for the duration of one build so each controller is resolved once.
    def callable(cache = {})
      lambda { |controller, action| capable?(controller, action, cache) }
    end

    def capable?(controller, action, cache = {})
      name = controller.to_s
      return false if name.empty?

      actions = cache[name]
      if actions.nil?
        klass = controller_class_name(name).safe_constantize
        actions = klass.respond_to?(:accept_api_auth) ? klass.accept_api_auth.map(&:to_s) : []
        cache[name] = actions
      end

      actions.include?(action.to_s)
    rescue StandardError
      cache[name] = []
      false
    end

    # "issues" => "IssuesController", "admin/users" => "Admin::UsersController"
    def controller_class_name(controller)
      modules = controller.to_s.split('/').map do |segment|
        segment.split('_').map do |word|
          word.empty? ? word : word[0].upcase + word[1..].to_s
        end.join
      end

      "#{modules.join('::')}Controller"
    end
  end
end
