module RedmineOpenapi
  module Graphql
    class AuthenticationError < UserFacingError
      def initialize(message = 'This operation requires a signed-in user')
        super(message, code: 'UNAUTHENTICATED')
      end
    end
  end
end
