module RedmineOpenapi
  # Turns route descriptors into the OpenAPI "paths" object.
  # Rails agnostic so the document structure can be unit tested.
  module SpecBuilder
    WRITE_METHODS = %w[post put patch].freeze
    JSON_SCHEMA = {type: 'object', additionalProperties: true}.freeze
    JSON_CONTENT = {'application/json' => {schema: JSON_SCHEMA}}.freeze
    API_SECURITY = [{RedmineApiKey: []}, {Oauth2: []}, {}].freeze

    module_function

    # routes: [{path:, controller:, action:, verb:}]
    # api_capable: callable(controller, action) -> truthy when the action
    #              accepts API key / OAuth authentication
    # api_only:    when true, actions that do not accept API authentication are
    #              left out entirely. The GraphQL facade uses this so it never
    #              exposes an HTML action as a field.
    # Returns [paths, tag_descriptions].
    def build(routes, api_capable:, api_only: false)
      paths = {}
      operation_ids = {}
      tags = {}

      routes.each do |route|
        ctrl = route[:controller].to_s
        act  = route[:action].to_s
        verb = route[:verb].to_s.downcase
        next if ctrl.empty? || act.empty? || verb.empty? || verb == 'options'

        tag = ctrl.tr('/', '_')
        capable = api_capable ? api_capable.call(ctrl, act) : false
        next if api_only && !capable

        RedmineOpenapi::RoutePath.templates(route[:path].to_s).each do |oa_path|
          oa_path = '/' if oa_path.empty?

          paths[oa_path] ||= {}
          next if paths[oa_path].key?(verb)

          tags[tag] ||= "Routes handled by the #{ctrl} controller"

          operation = {
            tags: [tag],
            summary: "#{ctrl}##{act}",
            description: "Rails route #{verb.upcase} #{oa_path} handled by #{ctrl}##{act}.",
            operationId: RedmineOpenapi::RoutePath.operation_id(verb, ctrl, act, operation_ids),
            parameters: path_parameters(oa_path),
            responses: responses_for(capable)
          }

          if capable
            operation[:security] = API_SECURITY
            operation[:requestBody] = request_body if WRITE_METHODS.include?(verb)
          end

          paths[oa_path][verb] = operation
        end
      end

      [paths, tags]
    end

    def path_parameters(oa_path)
      RedmineOpenapi::RoutePath.parameter_names(oa_path).map do |name|
        {name: name, in: 'path', required: true, schema: {type: 'string'}}
      end
    end

    def responses_for(api_capable)
      ok = {description: 'Success'}
      ok[:content] = JSON_CONTENT if api_capable

      {
        '200' => ok,
        '401' => {description: 'Unauthorized'},
        '404' => {description: 'Not Found'}
      }
    end

    def request_body
      {required: false, content: JSON_CONTENT}
    end
  end
end
