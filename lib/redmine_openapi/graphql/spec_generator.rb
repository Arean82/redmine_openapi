begin
  require 'redmine_openapi/graphql/type_inference'
  require 'redmine_openapi/graphql/shape_source'
rescue LoadError
  # Loaded by path in unit tests, where lib/ is not on the load path.
  require_relative 'type_inference'
  require_relative 'shape_source'
end

module RedmineOpenapi
  module Graphql
    # Derives the GraphQL schema from the generated OpenAPI document.
    #
    # Nothing here knows about issues, projects or any other model: every field
    # comes from one operation in the document. GET operations become query
    # fields, the rest become mutation fields, path parameters become required
    # arguments, declared query parameters become optional arguments and write
    # operations take an optional JSON body.
    #
    # Each resolver calls the REST route the operation describes, so the GraphQL
    # API is a facade over the same endpoints the OpenAPI document lists.
    module SpecGenerator
      MAX_FIELDS = 2000
      TYPE_PREFIX = 'Generated'
      WRITE_OPERATIONS = %w[post put patch delete].freeze
      SCALARS = {
        'integer' => 'Int',
        'number' => 'Float',
        'boolean' => 'Boolean',
        'string' => 'String'
      }.freeze

      module_function

      # Returns [query_type, mutation_type_or_nil]. Mutations are omitted
      # entirely when disabled, so the endpoint stays read-only.
      def build(document, registry = RedmineOpenapi::Graphql::Registry.instance,
                mutations: true, cost: nil, shapes: {})
        document = {} if document.nil?
        paths = document[:paths] || document['paths'] || {}
        cost ||= default_cost
        shapes ||= {}
        types = {}
        query = new_object('Query', 'Fields generated from the OpenAPI document.')
        mutation = nil
        seen = {}
        count = 0

        paths.each do |path, operations|
          path = path.to_s
          next unless operations.is_a?(Hash)

          inherited = declared_parameters(operations, [], document)

          operations.each do |verb, operation|
            next unless operation.is_a?(Hash)

            if count >= MAX_FIELDS
              warn "redmine_openapi: the OpenAPI document exceeds #{MAX_FIELDS} operations; the GraphQL schema is truncated"
              break
            end

            verb = verb.to_s.downcase
            next if verb == 'options' || verb == 'head'

            writable = verb != 'get'
            next if writable && !mutations

            name = unique_field_name(field_name(operation, verb, path), seen)
            count += 1

            if writable
              mutation ||= new_object('Mutation', 'Write operations generated from the OpenAPI document.')
              add_operation(mutation, name, path, verb, operation, document, inherited, cost, shapes, types)
            else
              add_operation(query, name, path, verb, operation, document, inherited, cost, shapes, types)
            end
          end
        end

        apply_registry(query, registry, :query_fields)
        apply_registry(mutation, registry, :mutation_fields) if mutations

        [query, mutation]
      end

      def new_object(name, description)
        klass = Class.new(GraphQL::Schema::Object)
        klass.graphql_name(name)
        klass.description(description)
        klass
      end

      # Arguments come from the path template, the operation's declared query
      # parameters, and for writes a JSON body.
      # A collection is recognised from the response itself: either a JSON array,
      # or the single-array wrapper Redmine uses ({"projects": [...]}). Nothing
      # about the route is assumed.
      def collection_shape?(descriptor)
        return false if descriptor.nil?

        return true if descriptor[:kind] == :array

        return false unless descriptor[:kind] == :object

        # Redmine wraps a list with metadata (total_count, offset, limit), so a
        # single array of objects among scalar metadata marks a collection.
        arrays = descriptor[:fields].values.select { |child| child[:kind] == :array }
        return false unless arrays.size == 1

        items = arrays.first[:items]
        items[:kind] == :object
      rescue StandardError
        false
      end

      # Maps a sampled response shape onto a GraphQL return type. Without a
      # shape the field stays a JSON scalar: exposed, but untyped.
      def response_type(descriptor, types, hint = nil)
        return RedmineOpenapi::Graphql::JsonScalar if descriptor.nil?

        case descriptor[:kind]
        when :scalar
          GraphQL::Types.const_get(descriptor[:type])
        when :array
          [response_type(descriptor[:items], types, hint), { :null => true }]
        when :object
          object_type(descriptor, types, hint)
        else
          RedmineOpenapi::Graphql::JsonScalar
        end
      end

      def object_type(descriptor, types, hint = nil)
        signature = RedmineOpenapi::Graphql::TypeInference.signature(descriptor)
        cached = types[signature]
        return cached unless cached.nil?

        klass = new_object(type_name(signature, hint), 'Generated from the sampled response of an operation.')
        types[signature] = klass

        descriptor[:fields].each do |key, child|
          field_name = graphql_key(key)
          next if field_name.nil?

          klass.field(field_name, response_type(child, types, "#{hint}#{graphql_type_fragment(key)}"), null: true)
          klass.define_method(field_name) do
            source = object
            next nil unless source.is_a?(Hash)

            value = source[key]
            value.nil? ? source[key.to_sym] : value
          end
        end

        klass
      end

      # A readable, stable type name. The digest is kept only as a tie-breaker
      # when two different shapes would otherwise share a name.
      def type_name(signature, hint = nil)
        base = hint.to_s.empty? ? nil : "#{TYPE_PREFIX}#{graphql_type_fragment(hint)}"
        base ||= "#{TYPE_PREFIX}Type"

        @type_names ||= {}
        claimed = @type_names[base]
        return base if claimed.nil? || claimed == signature

        @type_names[base] = signature
        "#{base}#{short_digest(signature)}"
      rescue StandardError
        base
      end

      # "get_issues_index" -> "GetIssuesIndex", "projects" -> "Projects"
      def graphql_type_fragment(text)
        text.to_s.split('_').map do |part|
          cleaned = part.each_char.select do |char|
            ('a'..'z').cover?(char) || ('A'..'Z').cover?(char) || ('0'..'9').cover?(char)
          end.join

          cleaned.empty? ? '' : cleaned[0].upcase + cleaned[1..].to_s
        end.join
      end

      def short_digest(signature)
        require 'digest/md5'
        Digest::MD5.hexdigest(signature.to_s)[0, 6]
      rescue StandardError
        ''
      end

      # JSON keys are not always valid GraphQL names; the resolver still reads
      # the original key, so nothing is lost.
      def graphql_key(key)
        name = key.to_s
        return nil if name.empty?

        sanitized = field_name({ :operationId => name }, 'field', '/')
        ('0'..'9').cover?(sanitized[0]) ? "__#{sanitized}" : sanitized
      end

      def default_cost
        return 1 unless defined?(RedmineOpenapi::Graphql::SchemaDefinition)

        RedmineOpenapi::Graphql::SchemaDefinition.rest_cost
      rescue StandardError
        1
      end

      def add_operation(type, name, path, verb, operation, document = {}, inherited = [],
                        cost = 1, shapes = {}, types = {})
        path_names = path_parameters(path)
        # Argument types are resolved here, outside the field block, where
        # `scalar` would resolve to GraphQL::Schema::Field#scalar.
        query_parameters = query_arguments(operation, document, inherited).map do |parameter|
          parameter.merge(:type => scalar(parameter[:type]))
        end
        writable = WRITE_OPERATIONS.include?(verb)
        description = operation[:summary] || operation['summary'] || "#{verb.to_s.upcase} #{path}"

        # The block runs with the field as self, which is where arguments are
        # declared; the closure supplies the names discovered above.
        shape = shapes[RedmineOpenapi::Graphql::ShapeSource.key(verb, path)]
        return_type = response_type(shape, types, name)
        declared_names = query_parameters.map { |parameter| parameter[:name] }
        paged = !writable && collection_shape?(shape)

        type.field(name, return_type, null: true,
                   description: description, complexity: cost) do
          path_names.each { |parameter| argument(parameter, GraphQL::Types::ID, required: true) }
          query_parameters.each do |parameter|
            argument(parameter[:name], parameter[:type], required: parameter[:required])
          end
          if paged
            argument(:offset, GraphQL::Types::Int, required: false) unless declared_names.include?(:offset)
            argument(:limit, GraphQL::Types::Int, required: false) unless declared_names.include?(:limit)
          end
          argument(:body, RedmineOpenapi::Graphql::JsonScalar, required: false) if writable
          # An untyped escape hatch for any filter the document does not declare.
          argument(:params, RedmineOpenapi::Graphql::JsonScalar, required: false) unless writable
        end

        type.define_method(name) do |**kwargs|
          query = kwargs.reject { |key, _value| path_names.include?(key) || key == :body || key == :params }

          RedmineOpenapi::Graphql::OperationExecutor.call(
            :path => path, :verb => verb, :params => kwargs, :context => context, :query => query
          )
        end
      end

      def scalar(type)
        name = SCALARS[type.to_s] || 'String'
        GraphQL::Types.const_get(name)
      end

      def path_parameters(path)
        names = []
        index = 0

        while (opening = path.index('{', index))
          closing = path.index('}', opening + 1)
          break if closing.nil?

          name = path[(opening + 1)...closing].to_s
          names << name.to_sym unless name.empty? || names.include?(name.to_sym)
          index = closing + 1
        end

        names
      end

      # Parameters declared by the operation, with path-item level parameters
      # and local $ref references resolved. OpenAPI allows both.
      def declared_parameters(operation, inherited = [], document = {}, seen_names = [])
        declared = operation[:parameters] || operation['parameters']
        parameters = inherited + (declared.is_a?(Array) ? declared : [])

        parameters.each_with_object([]) do |parameter, resolved|
          parameter = resolve_reference(parameter, document)
          next unless parameter.is_a?(Hash)

          name = (parameter[:name] || parameter['name']).to_s
          next if name.empty? || seen_names.include?(name)

          seen_names << name
          resolved << parameter
        end
      end

      # Resolves a local "#/components/..." reference; anything else is returned
      # unchanged so an unresolvable reference never breaks the build.
      def resolve_reference(value, document)
        return value unless value.is_a?(Hash)

        reference = value[:'$ref'] || value['$ref']
        return value unless reference.is_a?(String) && reference.start_with?('#/')

        node = document
        reference[2..].to_s.split('/').each do |segment|
          next if segment.empty?

          node = if node.is_a?(Hash)
                   node[segment.to_sym] || node[segment]
                 end

          return value if node.nil?
        end

        node.is_a?(Hash) ? node : value
      end

      # Query parameters declared by the operation, in document order.
      def query_arguments(operation, document = {}, inherited = [])
        declared = declared_parameters(operation, inherited, document)

        names = []

        declared.each_with_object([]) do |parameter, arguments|
          next unless parameter.is_a?(Hash)
          next unless (parameter[:in] || parameter['in']).to_s == 'query'

          name = (parameter[:name] || parameter['name']).to_s
          next if name.empty? || names.include?(name)

          names << name
          schema = parameter[:schema] || parameter['schema'] || {}
          arguments << {
            :name => name.to_sym,
            :type => schema[:type] || schema['type'],
            :required => !!(parameter[:required] || parameter['required'])
          }
        end
      end

      # Field names must be valid GraphQL names: letters, digits, underscore,
      # not starting with a digit.
      def field_name(operation, verb, path)
        raw = operation[:operationId] || operation['operationId'] || "#{verb}_#{path}"
        name = raw.to_s.each_char.map do |char|
          if char == '_' || ('a'..'z').cover?(char) || ('A'..'Z').cover?(char) || ('0'..'9').cover?(char)
            char
          else
            '_'
          end
        end.join

        name = "operation_#{name}" if name.empty? || ('0'..'9').cover?(name[0])
        name
      end

      # Two operations may share an operationId in a hand-written document.
      # A suffix keeps both instead of silently dropping the second.
      def unique_field_name(base, seen)
        return seen[base] = base unless seen.key?(base)

        suffix = 2
        suffix += 1 while seen.key?("#{base}_#{suffix}")

        "#{base}_#{suffix}".tap { |name| seen[name] = name }
      end

      # Fields contributed by other plugins are added on top of the generated set.
      def apply_registry(type, registry, collection)
        return if registry.nil? || type.nil?

        applied = type.instance_variable_get(:@applied_extensions) || []
        registry.public_send(collection).each do |name, block|
          next if applied.include?(name)

          begin
            block.call(type)
            applied << name
          rescue StandardError => e
            warn "redmine_openapi: GraphQL extension #{name} failed (#{e.class}: #{e.message})"
          end
        end
        type.instance_variable_set(:@applied_extensions, applied)
      end
    end
  end
end
