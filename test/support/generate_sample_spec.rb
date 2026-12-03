# Prints a sample OpenAPI document built from representative Rails route specs.
# Used by CI to validate the generated document structure with Spectral.
$LOAD_PATH.unshift File.expand_path('../../lib', __dir__)

require 'json'
require 'redmine_openapi/route_path'
require 'redmine_openapi/spec_builder'
require 'redmine_openapi/spec_document'

ROUTES = [
  {path: '/issues(.:format)', controller: 'issues', action: 'index', verb: 'get'},
  {path: '/issues(.:format)', controller: 'issues', action: 'create', verb: 'post'},
  {path: '/issues/:id(.:format)', controller: 'issues', action: 'show', verb: 'get'},
  {path: '/issues/:id(.:format)', controller: 'issues', action: 'update', verb: 'put'},
  {path: '/attachments/download/:id(.:format)', controller: 'attachments', action: 'download', verb: 'get'},
  {path: '/attachments/download/:id/:filename(.:format)', controller: 'attachments', action: 'download', verb: 'get'},
  {path: '/attachments/thumbnail/:id(/:size)(.:format)', controller: 'attachments', action: 'thumbnail', verb: 'get'},
  {path: '/projects/:id/repository/:repository_id/show/*path(.:format)', controller: 'repositories', action: 'show', verb: 'get'},
  {path: '/uploads', controller: 'attachments', action: 'upload', verb: 'post'},
  {path: '/', controller: 'welcome', action: 'index', verb: 'get'}
].freeze

API_CAPABLE = lambda do |ctrl, act|
  (ctrl == 'issues' && %w[index show create update].include?(act)) ||
    (ctrl == 'attachments' && act == 'upload')
end

paths, tags = RedmineOpenapi::SpecBuilder.build(ROUTES, api_capable: API_CAPABLE)
document = RedmineOpenapi::SpecDocument.build(
  version: '3.1.0',
  title: 'Redmine',
  server_url: 'http://localhost:3000',
  paths: paths,
  tags: tags
)

puts JSON.pretty_generate(document)
