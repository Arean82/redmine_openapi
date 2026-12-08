module RedmineOpenapi
  module Graphql
    # Extension point for other plugins.
    #
    # Registrations are plain blocks, so they can be collected before GraphQL is
    # loaded and applied when the schema class is defined. A registration made
    # after the schema exists is applied immediately.
    #
    #   RedmineOpenapi::Graphql::Registry.register_query_field(:risk_count) do |query_type|
    #     query_type.field :risk_count, Integer, null: false
    #     query_type.define_method(:risk_count) { Risk.visible.count }
    #   end
    #
    #   RedmineOpenapi::Graphql::Registry.register_type(RiskType)
    #   RedmineOpenapi::Graphql::Registry.register_mutation_field(:close_risk) do |mutation_type|
    #     mutation_type.field :close_risk, ..., mutation: CloseRiskMutation
    #   end
    class Registry
      OWNER_CONSTANT = :RedmineOpenapiSchema

      class << self
        def instance
          @instance ||= new
        end

        # Used by tests to start from an empty registry.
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

      end

      attr_reader :query_fields, :mutation_fields, :types

      def initialize
        @query_fields = {}
        @mutation_fields = {}
        @types = {}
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
        @types[name] = klass
        notify_owner
        name
      end

      def empty?
        @query_fields.empty? && @mutation_fields.empty? && @types.empty?
      end

      private

      def add(collection, name, block, kind)
        raise ArgumentError, "a #{kind} name is required" if name.nil?
        raise ArgumentError, "a block is required for #{kind} #{name}" unless block

        key = name.to_sym
        collection[key] = block
        notify_owner
        key
      end

      # A failure here must never break boot: an extension registered by a
      # third-party plugin is not worth taking the whole application down.
      def notify_owner
        return unless Object.const_defined?(OWNER_CONSTANT)

        owner = Object.const_get(OWNER_CONSTANT)
        return unless owner.respond_to?(:apply_extensions!)

        owner.apply_extensions!
      rescue StandardError => e
        warn "redmine_openapi: could not apply GraphQL extension (#{e.class}: #{e.message})"
      end
    end
  end
end
