# Load the Redmine test helper.
require File.expand_path(File.dirname(__FILE__) + '/../../../test/test_helper')

module RedmineOpenapi
  # Helpers shared by the plugin's tests.
  module TestHelper
    API_DOCS_PERMISSION = :view_api_documentation

    # Grants the documentation permission to a role for the duration of the test.
    def grant_api_documentation_permission(role = Role.find_by(name: 'Manager'))
      role.permissions = role.permissions | [API_DOCS_PERMISSION]
      role.save!
      role
    end
  end

  class IntegrationTest < Redmine::IntegrationTest
    include TestHelper
  end

  class TestCase < ActiveSupport::TestCase
    include TestHelper
  end
end
