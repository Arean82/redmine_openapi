if defined?(GraphQL::Schema)
  class RedmineOpenapiSchema < GraphQL::Schema
    query(RedmineOpenapi::Graphql::Types::QueryType)

    use GraphQL::Dataloader if defined?(GraphQL::Dataloader)

    # Bounds on the work one query can trigger.
    max_depth 12 if respond_to?(:max_depth)
    max_complexity 500 if respond_to?(:max_complexity)

    # Read-only by default; the mutation root exists only when the setting is on
    # and the target models are available.
    if RedmineOpenapi::Graphql::SchemaDefinition.mutations_enabled? &&
       defined?(RedmineOpenapi::Graphql::Mutations::MutationType)
      mutation(RedmineOpenapi::Graphql::Mutations::MutationType)
    end

    # Permitted failures carry a stable code; anything else is logged and
    # reported generically so internals never leak.
    rescue_from(RedmineOpenapi::Graphql::UserFacingError) do |error, _object, _args, _field, _context|
      raise GraphQL::ExecutionError.new(error.message, :extensions => { 'code' => error.code })
    end

    rescue_from(StandardError) do |error, _object, _args, _field, _context|
      if defined?(Rails) && Rails.respond_to?(:logger) && Rails.logger
        Rails.logger.error("redmine_openapi GraphQL error: #{error.class}: #{error.message}")
      end
      raise GraphQL::ExecutionError.new('Internal server error', :extensions => { 'code' => 'INTERNAL' })
    end

    class << self
      def available?
        true
      end

      # Applies registrations made by other plugins. Safe to call repeatedly.
      def apply_extensions!
        RedmineOpenapi::Graphql::Types.apply_query_extensions!(
          RedmineOpenapi::Graphql::Types::QueryType,
          RedmineOpenapi::Graphql::Registry.instance
        )

        if defined?(RedmineOpenapi::Graphql::Mutations::MutationType)
          RedmineOpenapi::Graphql::Mutations.apply_mutation_extensions!(
            RedmineOpenapi::Graphql::Mutations::MutationType,
            RedmineOpenapi::Graphql::Registry.instance
          )
        end

        types(*RedmineOpenapi::Graphql::Registry.instance.types.values)
        true
      rescue StandardError => e
        warn "redmine_openapi: GraphQL extensions could not be applied (#{e.class}: #{e.message})"
        false
      end
    end

    apply_extensions!
  end
else
  # The graphql gem is not installed. The constant must still be defined so
  # Zeitwerk can eager load this file and Redmine still boots.
  class RedmineOpenapiSchema
    def self.available?
      false
    end

    def self.apply_extensions!
      false
    end
  end
end
