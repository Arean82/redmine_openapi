module RedmineOpenapi
  module Graphql
    # Raised for failures that are safe to show to the caller. Anything else is
    # logged and reported as a generic message, so internals never leak.
    class UserFacingError < StandardError
      attr_reader :code

      def initialize(message, code: 'INVALID_INPUT')
        super(message)
        @code = code
      end
    end

    # Raised when the caller lacks the permission an operation needs.
    class ForbiddenError < UserFacingError
      def initialize(message = 'You are not allowed to perform this operation')
        super(message, code: 'FORBIDDEN')
      end
    end

    # Raised when the caller is not signed in and the operation needs an identity.
    class AuthenticationError < UserFacingError
      def initialize(message = 'This operation requires a signed-in user')
        super(message, code: 'UNAUTHENTICATED')
      end
    end

    # Raised when the addressed record does not exist or is not visible.
    class NotFoundError < UserFacingError
      def initialize(message = 'Record not found')
        super(message, code: 'NOT_FOUND')
      end
    end
  end
end
