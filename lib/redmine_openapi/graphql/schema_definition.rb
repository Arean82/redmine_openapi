module RedmineOpenapi
  module Graphql
    # Reads the plugin settings that change the shape of the schema. Kept here
    # so the autoloaded schema file only has to define RedmineOpenapiSchema.
    module SchemaDefinition
      MUTATIONS_SETTING = 'graphql_enable_mutations'
      MAX_DEPTH_SETTING = 'graphql_max_depth'
      MAX_COMPLEXITY_SETTING = 'graphql_max_complexity'
      REST_COST_SETTING = 'graphql_rest_cost'
      INTROSPECTION_SETTING = 'graphql_enable_introspection'
      TYPE_INFERENCE_SETTING = 'graphql_infer_types'
      DEFAULT_MAX_DEPTH = 12
      DEFAULT_MAX_COMPLEXITY = 500
      DEFAULT_REST_COST = 10
      ENABLED_VALUES = %w[1 true yes on].freeze

      module_function

      def plugin_settings
        defaults =
          begin
            plugin = Redmine::Plugin.find(:redmine_openapi)
            (plugin.settings || {})[:default] || {}
          rescue StandardError
            {}
          end

        stored =
          begin
            Setting.plugin_redmine_openapi || {}
          rescue StandardError
            {}
          end

        defaults.merge(stored)
      end

      def mutations_enabled?
        ENABLED_VALUES.include?(plugin_settings[MUTATIONS_SETTING].to_s.strip.downcase)
      end

      def max_depth
        positive_integer(plugin_settings[MAX_DEPTH_SETTING], DEFAULT_MAX_DEPTH)
      end

      def max_complexity
        positive_integer(plugin_settings[MAX_COMPLEXITY_SETTING], DEFAULT_MAX_COMPLEXITY)
      end

      # Every generated field performs one full REST round trip, so it is
      # charged more than a plain scalar field. Configurable because the real
      # cost depends on the endpoint behind it.
      def rest_cost
        positive_integer(plugin_settings[REST_COST_SETTING], DEFAULT_REST_COST)
      end

      # Response sampling issues one anonymous GET per collection operation, so
      # it can be switched off. Without it every generated field returns JSON.
      def type_inference_enabled?
        value = plugin_settings[TYPE_INFERENCE_SETTING].to_s.strip.downcase
        return true if value.empty?

        ENABLED_VALUES.include?(value)
      end

      def introspection_enabled?
        value = plugin_settings[INTROSPECTION_SETTING].to_s.strip.downcase
        return true if value.empty?

        ENABLED_VALUES.include?(value)
      end

      # Any non-positive or unparseable value falls back to the default rather
      # than silently disabling the limit.
      def positive_integer(value, fallback)
        number = Integer(value.to_s, 10)
        number.positive? ? number : fallback
      rescue ArgumentError, TypeError
        fallback
      end

      def registry
        RedmineOpenapi::Graphql::Registry.instance
      end
    end
  end
end
