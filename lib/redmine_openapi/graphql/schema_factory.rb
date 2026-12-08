module RedmineOpenapi
  module Graphql
    # Builds the GraphQL schema class from the current settings.
    #
    # The schema is not a frozen constant: `RedmineOpenapiSchema` keeps one
    # built instance and replaces it whenever the settings, the registry or the
    # document change. That is what lets mutations, introspection and type
    # inference be switched on and off without restarting the application.
    module SchemaFactory
      SIGNATURE_KEYS = %w[
        graphql_enable_mutations
        graphql_max_depth
        graphql_max_complexity
        graphql_rest_cost
        graphql_enable_introspection
        graphql_infer_types
      ].freeze

      module_function

      # Everything that can change the shape of the schema.
      def signature
        [
          SIGNATURE_KEYS.map { |key| SchemaDefinition.plugin_settings[key].to_s },
          Registry.instance.revision,
          document_identity
        ]
      end

      def document_identity
        document = SpecSource.document
        paths = document[:paths] || document['paths'] || {}
        operations = 0
        paths.each_value { |value| operations += value.size if value.is_a?(Hash) }
        [paths.size, operations, SpecSource.shapes.size]
      rescue StandardError
        [0, 0, 0]
      end

      def build
        klass = Class.new(GraphQL::Schema)
        query, mutation = SpecGenerator.build(
          SpecSource.document,
          Registry.instance,
          :mutations => SchemaDefinition.mutations_enabled?,
          :cost => SchemaDefinition.rest_cost,
          :shapes => SpecSource.shapes
        )

        klass.query(query)
        klass.mutation(mutation) if mutation
        klass.disable_introspection_entry_points unless SchemaDefinition.introspection_enabled?

        klass.max_depth(SchemaDefinition.max_depth) if klass.respond_to?(:max_depth)
        klass.max_complexity(SchemaDefinition.max_complexity) if klass.respond_to?(:max_complexity)

        klass.rescue_from(UserFacingError) do |error, _object, _args, _field, _context|
          raise GraphQL::ExecutionError.new(error.message, :extensions => { 'code' => error.code })
        end

        klass.rescue_from(StandardError) do |error, _object, _args, _field, _context|
          if defined?(Rails) && Rails.respond_to?(:logger) && Rails.logger
            Rails.logger.error("redmine_openapi GraphQL error: #{error.class}: #{error.message}")
          end
          raise GraphQL::ExecutionError.new('Internal server error', :extensions => { 'code' => 'INTERNAL' })
        end

        klass
      end
    end
  end
end
