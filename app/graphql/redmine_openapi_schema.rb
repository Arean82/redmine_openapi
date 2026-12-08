if defined?(GraphQL::Schema)
  # The schema is generated from the OpenAPI document: nothing here names a
  # model or a controller. GET operations become query fields, the rest become
  # mutation fields, and each resolver calls the REST route it describes.
  #
  # The built schema is held on `current` and rebuilt when the plugin settings,
  # the extension registry or the document change, so changing a setting takes
  # effect on the next request instead of requiring a restart.
  class RedmineOpenapiSchema
    class << self
      def current
        signature = RedmineOpenapi::Graphql::SchemaFactory.signature

        if @schema.nil? || @signature != signature
          @schema = RedmineOpenapi::Graphql::SchemaFactory.build
          @signature = signature
        end

        @schema
      end

      # Drops the built schema so the next request rebuilds it.
      def reset!
        @schema = nil
        @signature = nil
      end

      # Called from to_prepare after another plugin registers a field.
      def apply_extensions!
        reset!
        current
        true
      rescue StandardError => e
        warn "redmine_openapi: could not apply GraphQL extensions (#{e.class}: #{e.message})"
        false
      end

      def available?
        true
      end

      def execute(*args, **kwargs)
        current.execute(*args, **kwargs)
      end

      def to_definition(*args, **kwargs)
        current.to_definition(*args, **kwargs)
      end

      def query
        current.query
      end

      def mutation
        current.mutation
      end

      def types
        current.types
      end

      def query_field_count
        current.query ? current.query.fields.size : 0
      end

      def mutation_field_count
        current.mutation ? current.mutation.fields.size : 0
      end
    end
  end
else
  # The graphql gem is not installed. The constant must still be defined so
  # Zeitwerk can eager load this file and Redmine still boots.
  class RedmineOpenapiSchema
    class << self
      def available?
        false
      end

      def query_field_count
        0
      end

      def mutation_field_count
        0
      end

      def apply_extensions!
        false
      end

      def reset!
        nil
      end
    end
  end
end
