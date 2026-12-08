module RedmineOpenapi
  module Graphql
    module Types
      # Permission that governs reading Sensei proposals. It belongs to the
      # redmine_sensei plugin; only used when that model is present.
      SENSEI_VIEW_PERMISSION = :view_sensei_proposals

      # Lazy references keep the type graph readable: these constants are not
      # assigned until every class in this file has been defined.
      USER_TYPE = 'RedmineOpenapi::Graphql::Types::UserType'.freeze
      PROJECT_TYPE = 'RedmineOpenapi::Graphql::Types::ProjectType'.freeze
      ISSUE_TYPE = 'RedmineOpenapi::Graphql::Types::IssueType'.freeze

      # Static costs, so a query that walks a cyclic association path cannot
      # inflate the computed complexity.
      SINGLE_COST = 1
      LIST_COST = 20
    end
  end
end

if defined?(GraphQL::Schema::Object)
  module RedmineOpenapi
    module Graphql
      module Types
        class BaseObject < GraphQL::Schema::Object
          def current_user
            context[:current_user]
          end

          def viewer_signed_in?
            !current_user.nil? && current_user.logged?
          end

          def viewer_admin?
            viewer_signed_in? && current_user.admin?
          end

          def self.dataloader_supported?
            defined?(GraphQL::Dataloader) &&
              defined?(RedmineOpenapi::Graphql::Sources::RecordSource)
          end

          # Returns the record, batched when a dataloader is available.
          def load_record(model, id)
            return nil if id.nil?
            return model.find_by(:id => id) unless self.class.dataloader_supported?

            begin
              context.dataloader
                     .with(RedmineOpenapi::Graphql::Sources::RecordSource, model)
                     .load(id)
            rescue StandardError
              model.find_by(:id => id)
            end
          end
        end

        class UserType < BaseObject
          graphql_name 'User'
          description 'A Redmine account.'

          field :id, ID, null: false
          field :login, String, null: false
          field :firstname, String, null: true
          field :lastname, String, null: true
          field :mail, String, null: true,
                description: 'Visible to administrators and to the user themselves only.'
          field :admin, Boolean, null: true,
                description: 'Visible to administrators and to the user themselves only.'
          field :status, Integer, null: false
          field :created_on, GraphQL::Types::ISO8601DateTime, null: true
          field :last_login_on, GraphQL::Types::ISO8601DateTime, null: true

          def mail
            return nil unless can_see_private_attributes?

            object.mail
          end

          def admin
            return nil unless can_see_private_attributes?

            object.admin?
          end

          private

          def can_see_private_attributes?
            viewer_admin? || (viewer_signed_in? && current_user.id == object.id)
          end
        end

        class TrackerType < BaseObject
          graphql_name 'Tracker'
          field :id, ID, null: false
          field :name, String, null: false
        end

        class IssueStatusType < BaseObject
          graphql_name 'IssueStatus'
          field :id, ID, null: false
          field :name, String, null: false
          field :is_closed, Boolean, null: false

          def is_closed
            object.is_closed?
          end
        end

        # Declared before ProjectType so ProjectType can build its connection.
        class IssueType < BaseObject
          graphql_name 'Issue'
          description 'A Redmine issue.'

          field :id, ID, null: false
          field :subject, String, null: false
          field :description, String, null: true
          field :project_id, Integer, null: false
          field :status_id, Integer, null: false
          field :priority_id, Integer, null: false
          field :done_ratio, Integer, null: false
          field :tracker_id, Integer, null: false
          field :author_id, Integer, null: false
          field :assigned_to_id, Integer, null: true
          field :start_date, GraphQL::Types::ISO8601Date, null: true
          field :due_date, GraphQL::Types::ISO8601Date, null: true
          field :estimated_hours, Float, null: true
          field :created_on, GraphQL::Types::ISO8601DateTime, null: true
          field :updated_on, GraphQL::Types::ISO8601DateTime, null: true
          # Explicit costs: associations can cycle (issue -> project -> issues),
          # and the legacy complexity calculation would otherwise explode.
          field :project, PROJECT_TYPE, null: true, complexity: SINGLE_COST
          field :tracker, 'RedmineOpenapi::Graphql::Types::TrackerType', null: true, complexity: SINGLE_COST
          field :status, 'RedmineOpenapi::Graphql::Types::IssueStatusType', null: true, complexity: SINGLE_COST
          field :author, USER_TYPE, null: true, complexity: SINGLE_COST
          field :assigned_to, USER_TYPE, null: true, complexity: SINGLE_COST

          def project
            load_record(::Project, object.project_id)
          end

          def tracker
            load_record(::Tracker, object.tracker_id)
          end

          def status
            load_record(::IssueStatus, object.status_id)
          end

          def author
            load_record(::User, object.author_id)
          end

          def assigned_to
            load_record(::User, object.assigned_to_id)
          end
        end

        class ProjectType < BaseObject
          graphql_name 'Project'
          description 'A Redmine project.'

          field :id, ID, null: false
          field :name, String, null: false
          field :identifier, String, null: false
          field :description, String, null: true
          field :status, Integer, null: false
          field :is_public, Boolean, null: false
          field :created_on, GraphQL::Types::ISO8601DateTime, null: true
          field :updated_on, GraphQL::Types::ISO8601DateTime, null: true
          field :parent, PROJECT_TYPE, null: true, complexity: SINGLE_COST
          field :issues, IssueType.connection_type, null: false, max_page_size: 100, complexity: LIST_COST

          def is_public
            object.is_public?
          end

          def parent
            load_record(::Project, object.parent_id)
          end

          def issues
            ::Issue.visible.where(:project_id => object.id).order(:id => :asc)
          end
        end

        if defined?(::SenseiProposal)
          class ProposalType < BaseObject
            graphql_name 'Proposal'
            description 'A Sensei proposal awaiting review.'

            field :id, ID, null: false
            field :status, String, null: false
            field :output_kind, String, null: false
            field :target_type, String, null: false
            field :issue_id, Integer, null: false
            field :project_id, Integer, null: false
            field :rejection_reason, String, null: true
            field :created_on, GraphQL::Types::ISO8601DateTime, null: true
            field :project, PROJECT_TYPE, null: true, complexity: SINGLE_COST
            field :issue, ISSUE_TYPE, null: true, complexity: SINGLE_COST

            def project
              load_record(::Project, object.project_id)
            end

            def issue
              load_record(::Issue, object.issue_id)
            end
          end
        end

        class QueryType < BaseObject
          graphql_name 'Query'

          field :current_user, USER_TYPE, null: true, complexity: SINGLE_COST
          field :projects, ProjectType.connection_type, null: false, max_page_size: 100, complexity: LIST_COST do
            argument :status, Integer, required: false
          end
          field :issues, IssueType.connection_type, null: false, max_page_size: 100, complexity: LIST_COST do
            argument :project_id, ID, required: false
            argument :status_id, ID, required: false
            argument :assigned_to_id, ID, required: false
            argument :tracker_id, ID, required: false
          end
          field :issue, ISSUE_TYPE, null: true, complexity: SINGLE_COST,
                description: 'A single issue the viewer may see.' do
            argument :id, ID, required: true
          end
          field :project, PROJECT_TYPE, null: true, complexity: SINGLE_COST,
                description: 'A single project the viewer may see.' do
            argument :id, ID, required: false
            argument :identifier, String, required: false
          end

          if defined?(::SenseiProposal)
            field :proposals, ProposalType.connection_type, null: false, max_page_size: 100,
                  complexity: LIST_COST do
              argument :status, String, required: false
              argument :project_id, ID, required: false
            end

            def proposals(status: nil, project_id: nil)
              scope = proposal_scope
              scope = scope.where(:status => status) unless status.to_s.strip.empty?
              scope = scope.where(:project_id => project_id) unless project_id.to_s.strip.empty?
              scope.order(:created_at => :desc, :id => :desc)
            end

            # Only proposals in projects where the viewer may review or read.
            def proposal_scope
              viewer = context[:current_user]
              allowed = ::Project.allowed_to(viewer, SENSEI_VIEW_PERMISSION).select(:id)
              ::SenseiProposal.where(:project_id => allowed).joins(:issue)
            end
          end

          # Resolved from the context directly: calling viewer_signed_in? here
          # would resolve the overridden field method and recurse forever.
          def current_user
            user = context[:current_user]
            user && user.logged? ? user : nil
          end

          def projects(status: nil)
            scope = ::Project.visible.order(:id => :asc)
            scope = scope.where(:status => status) unless status.nil?
            scope
          end

          def issues(project_id: nil, status_id: nil, assigned_to_id: nil, tracker_id: nil)
            scope = ::Issue.visible.order(:id => :desc)
            scope = scope.where(:project_id => project_id) unless project_id.nil?
            scope = scope.where(:status_id => status_id) unless status_id.nil?
            scope = scope.where(:assigned_to_id => assigned_to_id) unless assigned_to_id.nil?
            scope = scope.where(:tracker_id => tracker_id) unless tracker_id.nil?
            scope
          end

          def issue(id:)
            ::Issue.visible.find_by(:id => id)
          end

          def project(id: nil, identifier: nil)
            scope = ::Project.visible
            if id.nil? && !identifier.to_s.strip.empty?
              return scope.find_by(:identifier => identifier)
            end

            scope.find_by(:id => id)
          end
        end

        # Applies query fields registered by other plugins. Idempotent: a block
        # runs once per field name, so a late registration is added without
        # duplicating fields already present from the schema load.
        def self.apply_query_extensions!(query_type, registry)
          applied = query_type.instance_variable_get(:@applied_extensions) || []
          registry.query_fields.each do |name, block|
            next if applied.include?(name)

            begin
              block.call(query_type)
              applied << name
            rescue StandardError => e
              warn "redmine_openapi: GraphQL query extension #{name} failed (#{e.class}: #{e.message})"
            end
          end
          query_type.instance_variable_set(:@applied_extensions, applied)
        end
      end
    end
  end
else
  module RedmineOpenapi
    module Graphql
      module Types
      end
    end
  end
end
