module RedmineOpenapi
  module Graphql
    # Extension point for other plugins.
    #
    # Registration is pure data: it records a block and bumps a revision. The
    # schema applies everything in one explicit step, and a registration made
    # after the schema exists triggers that step through the revision check.
    class Registry
      class << self
        def instance
          @instance ||= new
        end

        def reset!
          @instance = new
        end

        def register_query_field(name, &block)
          instance.register_query_field(name, &block)
        end

        def register_mutation_field(name, &block)
          instance.register_mutation_field(name, &block)
        end

        def register_type(klass)
          instance.register_type(klass)
        end

        def query_fields
          instance.query_fields
        end

        def mutation_fields
          instance.mutation_fields
        end

        def types
          instance.types
        end

        def revision
          instance.revision
        end
      end

      attr_reader :query_fields, :mutation_fields, :types, :revision

      def initialize
        @query_fields = {}
        @mutation_fields = {}
        @types = {}
        @revision = 0
      end

      def register_query_field(name, &block)
        add(@query_fields, name, block, 'query field')
      end

      def register_mutation_field(name, &block)
        add(@mutation_fields, name, block, 'mutation field')
      end

      def register_type(klass)
        raise ArgumentError, 'a type class is required' if klass.nil?

        name = klass.respond_to?(:graphql_name) ? klass.graphql_name : klass.to_s
        return name if @types[name].equal?(klass)

        @types[name] = klass
        bump!
        name
      end

      def empty?
        @query_fields.empty? && @mutation_fields.empty? && @types.empty?
      end

      private

      # Applying after each registration is safe: the schema appends fields and
      # types in place, so a partly populated registry yields a smaller schema,
      # never a broken one.
      def bump!
        @revision += 1
        return unless Object.const_defined?(:RedmineOpenapiSchema)

        owner = Object.const_get(:RedmineOpenapiSchema)
        return unless owner.respond_to?(:apply_extensions!)

        owner.apply_extensions!
      rescue StandardError => e
        warn "redmine_openapi: could not apply GraphQL extension (#{e.class}: #{e.message})"
      end

      def add(collection, name, block, kind)
        raise ArgumentError, "a #{kind} name is required" if name.nil?
        raise ArgumentError, "a block is required for #{kind} #{name}" unless block

        key = name.to_sym
        return key if collection.key?(key)

        collection[key] = block
        bump!
        key
      end
    end
  end
end
