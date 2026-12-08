module RedmineOpenapi
  module Graphql
    # Pass-through scalar for free-form JSON columns.
    #
    # When the graphql gem is present this constant is a real scalar class. When
    # it is absent the constant stays a plain module, so this file still loads
    # and Zeitwerk can eager load it without the gem installed.
    module JsonScalar
      def self.coerce_input(value, _context)
        value
      end

      def self.coerce_result(value, _context)
        value
      end

      def self.graphql_name
        'JSON'
      end
    end
  end
end

if defined?(::GraphQL::Schema::Scalar)
  module RedmineOpenapi
    module Graphql
      # Redefining the constant is intentional: it upgrades the stub above into
      # a GraphQL scalar. Removing the old one first keeps the load silent.
      remove_const(:JsonScalar) if const_defined?(:JsonScalar, false)

      JsonScalar = Class.new(::GraphQL::Schema::Scalar) do
        graphql_name 'JSON'

        def self.coerce_input(value, _context)
          value
        end

        def self.coerce_result(value, _context)
          value
        end
      end
    end
  end
end
