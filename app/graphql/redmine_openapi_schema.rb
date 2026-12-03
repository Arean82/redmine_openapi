if defined?(GraphQL::Schema)
  module RedmineOpenapiTypes
    class UserType < GraphQL::Schema::Object
      field :id, ID, null: false
      field :login, String, null: false
      field :firstname, String, null: true
      field :lastname, String, null: true
      field :mail, String, null: true
      field :admin, Boolean, null: false
    end

    class ProjectType < GraphQL::Schema::Object
      field :id, ID, null: false
      field :name, String, null: false
      field :identifier, String, null: false
      field :description, String, null: true
      field :status, Integer, null: false
    end

    class IssueType < GraphQL::Schema::Object
      field :id, ID, null: false
      field :subject, String, null: false
      field :description, String, null: true
      field :project_id, Integer, null: false
      field :status_id, Integer, null: false
      field :priority_id, Integer, null: false
      field :done_ratio, Integer, null: false
    end

    class QueryType < GraphQL::Schema::Object
      field :current_user, UserType, null: true

      field :projects, [ProjectType], null: false do
        argument :limit, Integer, required: false, default_value: 25
      end

      field :issues, [IssueType], null: false do
        argument :project_id, Integer, required: false
        argument :limit, Integer, required: false, default_value: 25
      end

      def current_user
        User.current.logged? ? User.current : nil
      end

      def projects(limit:)
        Project.visible.limit([limit, 100].min).to_a
      end

      def issues(project_id: nil, limit: 25)
        scope = Issue.visible
        scope = scope.where(project_id: project_id) if project_id.present?
        scope.order(id: :desc).limit([limit, 100].min).to_a
      end
    end
  end

  class RedmineOpenapiSchema < GraphQL::Schema
    query(RedmineOpenapiTypes::QueryType)

    # Bound the work a single query can trigger.
    max_depth 10 if respond_to?(:max_depth)
    max_complexity 300 if respond_to?(:max_complexity)

    def self.available?
      true
    end
  end
else
  # The graphql gem is not installed. The constant must still be defined so
  # Zeitwerk can eager load this file without breaking the application boot.
  class RedmineOpenapiSchema
    def self.available?
      false
    end
  end
end
