#!/bin/sh
# Runs the plugin's host-application suites.
#
# Redmine's .bundle/config excludes the development and test groups, so the
# plugin points Bundler at its own config for the duration of the run. No
# project file is modified.
set -e

APP_ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
PLUGIN=$(cd "$(dirname "$0")/.." && pwd)
cd "$APP_ROOT"

export BUNDLE_GEMFILE="$APP_ROOT/Gemfile"
export BUNDLE_APP_CONFIG="$PLUGIN/test/bundle_config"
export RAILS_ENV=test

bundle exec ruby -Itest "$PLUGIN/test/unit/redmine_openapi/graphql_schema_test.rb"
bundle exec ruby -Itest "$PLUGIN/test/functional/redmine_graphql_controller_test.rb"
