begin
  require 'json'
  require 'fileutils'
rescue LoadError
  # Both are stdlib; the guard keeps the file loadable in a restricted process.
end

begin
  require 'redmine_openapi/graphql/schema_definition'
rescue LoadError
  require_relative 'schema_definition'
end

module RedmineOpenapi
  module Graphql
    # Samples the API the document describes and records the shape of each
    # response, so the generator can build real object types instead of
    # returning an opaque JSON scalar everywhere.
    #
    # Nothing here is guessed. A shape is the type descriptor read off an actual
    # response (see TypeInference). When a response cannot be sampled the shape
    # is absent and the field keeps the JSON scalar, so an unsampled route is
    # still exposed, just untyped.
    #
    # Collection responses are also reused for the operations that address one
    # of their members: `GET /issues` yields the element type used by
    # `GET /issues/{id}` and by `POST /issues`. That relation is read from the
    # path itself, not from a model.
    module ShapeSource
      MAX_SAMPLES = 400
      # Where the optional sampling identity comes from. A name in the
      # environment or a plugin setting, never a Redmine class.
      ENV_KEY = 'REDMINE_OPENAPI_SAMPLING_API_KEY'
      SETTING_KEY = 'graphql_sampling_api_key'

      class << self
        # Returns { "get /issues" => descriptor }.
        def shapes(document, options = {})
          cache_path = options[:cache_path]
          fingerprint = options[:fingerprint]
          cached = read_cache(cache_path, fingerprint)
          return cached unless cached.nil?

          sampled = sample(document, options[:sampler] || default_sampler)
          write_cache(cache_path, fingerprint, sampled)
          sampled
        end

        def key(verb, path)
          "#{verb.to_s.downcase} #{path}"
        end

        # Removes the last path segment, so "/issues/{id}" becomes "/issues".
        def parent_path(path)
          text = path.to_s
          index = text.rindex('/')
          return '' if index.nil? || index.zero?

          text[0, index]
        end

        def sample(document, sampler)
          paths = document[:paths] || document['paths'] || {}
          collections = {}
          shapes = {}
          @samples = 0
          @ids = {}

          paths.each do |path, operations|
            path = path.to_s
            next unless operations.is_a?(Hash)

            operations.each do |verb, operation|
              next unless operation.is_a?(Hash)

              verb = verb.to_s.downcase
              next unless verb == 'get'
              next unless path_parameters(path).empty?
              break if @samples >= MAX_SAMPLES

              payload = fetch(sampler, path)
              next if payload.nil?

              descriptor = TypeInference.descriptor(payload)
              shapes[key(verb, path)] = descriptor

              if descriptor[:kind] == :array && descriptor[:items][:kind] == :object
                collections[path] = descriptor[:items]
                remember_id(path, payload)
              end
            end
          end

          sample_member_endpoints(collections, shapes, sampler)
          sample_parameterized_endpoints(paths, shapes, sampler)
          apply_member_shapes(paths, collections, shapes)
        end

        # A member endpoint can only be sampled with a real id. The id is taken
        # from the collection payload that was just read, so nothing is invented.
        def sample_member_endpoints(collections, shapes, sampler)
          collections.each do |path, item|
            id = ids[path]
            next if id.nil?

            member = "#{path}/#{id}"
            next if shapes.key?(key('get', member))

            payload = fetch(sampler, member)
            next if payload.nil?

            descriptor = TypeInference.descriptor(payload)
            shapes[key('get', member)] = descriptor

            next unless descriptor[:kind] == :object

            # The member response is the authoritative shape: replace the
            # element type read from the collection with it.
            collections[path] = descriptor.merge(:fields => descriptor[:fields])
          end
        end

        # Verbs whose response is the resource itself. DELETE is excluded: it
        # normally answers with an empty body, so typing it as the resource
        # would describe a response that is not sent.
        MEMBER_VERBS = %w[get post put patch].freeze

        # Uses a sampled element type for the operations that act on one member
        # of a collection: `GET /issues/{id}`, `POST /issues`, `PUT /issues/{id}`.
        def apply_member_shapes(paths, collections, shapes)
          return shapes if collections.empty?

          paths.each do |path, operations|
            path = path.to_s
            next unless operations.is_a?(Hash)

            item = collections[path]
            if item.nil?
              apply_parent_shape(path, operations, collections, shapes)
              next
            end

            operations.each_key do |verb|
              verb = verb.to_s.downcase
              next unless MEMBER_VERBS.include?(verb)

              shapes[key(verb, "#{path}/{id}")] = item
              shapes[key(verb, path)] = item unless verb == 'get'
            end
          end

          shapes
        end

        # "/issues/{id}" inherits the element type sampled from "/issues".
        def apply_parent_shape(path, operations, collections, shapes)
          parent = parent_path(path)
          item = collections[parent]
          return if item.nil?

          operations.each_key do |verb|
            verb = verb.to_s.downcase
            next unless MEMBER_VERBS.include?(verb)

            shapes[key(verb, path)] = item
          end
        end

        # A nested endpoint addresses a record by a foreign key, such as
        # "/projects/{project_id}/budget". The value is borrowed from a
        # collection that was already sampled: the parameter "project_id"
        # matches the collection "/projects" because its last segment starts
        # with the parameter name. Nothing domain specific is assumed.
        def sample_parameterized_endpoints(paths, shapes, sampler)
          paths.each do |path, operations|
            path = path.to_s
            next unless operations.is_a?(Hash)

            parameters = path_parameters(path)
            next if parameters.empty?
            next unless operations.keys.map { |verb| verb.to_s.downcase }.include?('get')
            next if shapes.key?(key('get', path))

            resolved = resolve_parameters(parameters)
            next if resolved.nil?

            target = substitute(path, resolved)
            next if target.nil? || ids.key?(target)

            payload = fetch(sampler, target)
            next if payload.nil?

            shapes[key('get', path)] = TypeInference.descriptor(payload)
          end
        end

        def resolve_parameters(parameters)
          resolved = {}

          parameters.each do |parameter|
            value = id_for_parameter(parameter)
            return nil if value.nil?

            resolved[parameter] = value
          end

          resolved
        end

        # "project_id" finds the sampled collection whose last segment starts
        # with "project" and borrows the id recorded from it.
        def id_for_parameter(parameter)
          base = parameter.to_s
          base = base[0, base.length - 3] if base.end_with?('_id')
          return nil if base.empty?

          ids.each do |collection, value|
            segment = last_segment(collection).to_s
            next if segment.empty?

            return value if segment == base || segment == "#{base}s" || segment.start_with?(base)
          end

          nil
        end

        def last_segment(path)
          index = path.to_s.rindex('/')

          index.nil? ? path.to_s : path.to_s[(index + 1)..].to_s
        end

        def substitute(path, values)
          out = +''
          index = 0

          while index < path.length
            char = path[index]
            if char == '{'
              closing = path.index('}', index + 1)
              return nil if closing.nil?

              name = path[(index + 1)...closing]
              value = values[name]
              return nil if value.nil?

              out << value.to_s
              index = closing + 1
            else
              out << char
              index += 1
            end
          end

          out
        end

        # Ids read from the collection payload, used to sample member endpoints.
        def remember_id(path, payload)
          element = payload.is_a?(Array) ? payload.first : payload
          return unless element.is_a?(Hash)

          id = element['id'] || element[:id]
          return if id.nil? || id.to_s.empty?

          ids[path] = id
        end

        def ids
          @ids ||= {}
        end

        # One counter for every request made, so a document with many paths
        # cannot multiply the work through member sampling.
        def fetch(sampler, path)
          return nil if @samples.to_i >= MAX_SAMPLES

          @samples = @samples.to_i + 1
          payload = sampler.call(path)
          payload.is_a?(Hash) || payload.is_a?(Array) ? payload : nil
        rescue StandardError
          nil
        end

        def path_parameters(path)
          names = []
          index = 0

          while (opening = path.index('{', index))
            closing = path.index('}', opening + 1)
            break if closing.nil?

            names << path[(opening + 1)...closing]
            index = closing + 1
          end

          names
        end

        # Performs one anonymous GET against the application so a shape can be
        # read. Never raises: an endpoint that refuses an anonymous caller
        # simply yields no shape.
        # Performs one anonymous GET against the application so a shape can be
        # read. Never raises: an endpoint that refuses the caller simply yields
        # no shape.
        def default_sampler
          lambda do |path|
            next nil unless defined?(::Rails) && ::Rails.respond_to?(:application)
            next nil unless defined?(::Rack::MockRequest)

            env = ::Rack::MockRequest.env_for(
              sampling_path(path), :method => 'GET', 'HTTP_ACCEPT' => 'application/json'
            )
            key = sampling_api_key
            env['HTTP_X_REDMINE_API_KEY'] = key unless key.nil?

            status, headers, body = ::Rails.application.call(env)
            next nil unless json_response?(headers)
            next nil unless status.to_i.between?(200, 299)

            buffer = +''
            body.each { |chunk| buffer << chunk.to_s }
            buffer.strip.empty? ? nil : ::JSON.parse(buffer)
          end
        end

        # Sampling may need an identity, because an endpoint behind a permission
        # gate answers 403 to anyone else. No Redmine model is named here: the
        # key comes from the environment or from the plugin settings, so the
        # plugin stays independent of the application's classes.
        def sampling_api_key
          return @sampling_api_key if defined?(@sampling_api_key)

          @sampling_api_key = configured_api_key
        end

        def configured_api_key
          from_env = ENV[ENV_KEY].to_s.strip
          return from_env unless from_env.empty?

          from_settings = SchemaDefinition.plugin_settings[SETTING_KEY].to_s.strip
          from_settings.empty? ? nil : from_settings
        rescue StandardError
          nil
        end


        # Redmine treats a request as an API request only when the format is
        # explicit, so the sample asks for the JSON representation.
        def sampling_path(path)
          text = path.to_s
          return text if text.empty?

          last = text.rindex('/')
          segment = last.nil? ? text : text[(last + 1)..].to_s
          segment.include?('.') ? text : "#{text}.json"
        end

        def reset_sampling_key!
          remove_instance_variable(:@sampling_api_key) if instance_variable_defined?(:@sampling_api_key)
        end

        # An HTML response tells us nothing about a JSON type, so it is skipped
        # rather than inferred from markup.
        def json_response?(headers)
          headers.each do |name, value|
            next unless name.to_s.downcase == 'content-type'

            type = value.to_s.downcase
            return type.include?('json')
          end

          false
        end

        def read_cache(cache_path, fingerprint)
          return nil if cache_path.nil? || fingerprint.nil?
          return nil unless ::File.file?(cache_path)

          payload = ::JSON.parse(::File.read(cache_path))
          return nil unless payload.is_a?(Hash)
          return nil unless payload['fingerprint'] == fingerprint

          shapes = restore(payload['shapes'])
          # An empty cache is never trusted: it means a previous run could not
          # sample anything, and caching that would disable type inference for
          # good instead of retrying once the environment allows it.
          return nil if shapes.nil? || shapes.empty?

          shapes
        rescue StandardError
          nil
        end

        def write_cache(cache_path, fingerprint, shapes)
          return if cache_path.nil? || fingerprint.nil?
          return if shapes.nil? || shapes.empty?

          directory = ::File.dirname(cache_path)
          ::FileUtils.mkdir_p(directory) unless ::File.directory?(directory)
          ::File.write(
            cache_path,
            ::JSON.generate('fingerprint' => fingerprint, 'shapes' => shapes)
          )
        rescue StandardError
          nil
        end

        # Symbols do not survive JSON, so kind names are restored on read.
        def restore(shapes)
          return nil unless shapes.is_a?(Hash)

          shapes.each_with_object({}) do |(name, descriptor), result|
            restored = symbolize(descriptor)
            result[name] = restored unless restored.nil?
          end
        end

        def symbolize(descriptor)
          return nil unless descriptor.is_a?(Hash)

          kind = descriptor['kind'] || descriptor[:kind]
          return nil if kind.nil?

          kind = kind.to_s.to_sym

          case kind
          when :scalar
            TypeInference.scalar(descriptor['type'] || descriptor[:type])
          when :array
            items = symbolize(descriptor['items'] || descriptor[:items]) || TypeInference.json
            { :kind => :array, :items => items }
          when :object
            fields = descriptor['fields'] || descriptor[:fields] || {}
            restored = fields.each_with_object({}) do |(name, value), inner|
              child = symbolize(value)
              inner[name.to_s] = child unless child.nil?
            end
            restored.empty? ? TypeInference.json : { :kind => :object, :fields => restored }
          else
            TypeInference.json
          end
        end
      end
    end
  end
end
