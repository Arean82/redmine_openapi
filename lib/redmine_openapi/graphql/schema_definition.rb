module RedmineOpenapi
  module Graphql
    # Reads the plugin settings that change the shape of the schema. Kept here
    # so the autoloaded schema file only has to define RedmineOpenapiSchema.
    module SchemaDefinition
      MUTATIONS_SETTING = 'graphql_enable_mutations'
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

      def registry
        RedmineOpenapi::Graphql::Registry.instance
      end
    end
  end
end
