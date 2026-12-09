# Changelog

All notable changes to this plugin are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
The version documented here is the plugin version declared in `init.rb`, not the
OpenAPI version of the generated document.

## [1.1.0] - 2026-12-09

### Changed

- **GraphQL schema generated from the OpenAPI document.** Only API-capable
  operations are generated, so HTML actions such as `#new` and `#edit` are never
  exposed as fields. Every GET operation becomes a query field and every write
  operation a mutation field; path parameters become required `ID` arguments and
  declared query parameters become optional arguments. The hand-written model types, mutations and the
  plugin-specific adapter are gone, so the plugin names no other plugin and no
  Redmine model.
- **`graphql_enable_mutations` is honoured.** When off, no mutation root is
  generated and a `mutation` document is rejected by the schema.
- **Generated fields can be filtered.** `SpecBuilder` declares the operation's
  query parameters, the generator turns them into arguments, and every GET field
  also accepts `params: JSON` for filters the document does not declare.
  `OperationExecutor` appends them to the REST request as a query string.

### Added

- **Typed pagination.** A field takes `offset` and `limit` arguments when its
  sampled response is a collection (Redmine's list envelope or a bare array).
  Same names and semantics as the REST API; no route-specific knowledge.
- **Readable generated type names.** `GeneratedGetProjectsIndex` and
  `GeneratedGetProjectsIndexProjects` instead of a digest. A digest suffix
  remains only as a tie-breaker between two identical-looking shapes.
- **`REDMINE_OPENAPI_SAMPLING_API_KEY`** (or the `graphql_sampling_api_key`
  setting). Response sampling no longer looks up an administrator through a
  Redmine model; the optional identity is configuration, so the plugin names no
  application class.

- **Typed results inferred from real responses.** Collection endpoints are
  sampled once at boot and the response shape becomes a real GraphQL object
  type, so fields are no longer all `JSON`. Sampling reads keys and value types
  off the actual payload; nothing is declared per model. Unsampled operations,
  and every operation when `graphql_infer_types` is off, keep the `JSON` scalar.
  Shapes are cached in `tmp/redmine_openapi_graphql_shapes.json`.
- **`graphql_infer_types`** (default on). Turns response sampling off.
- **`graphql_rest_cost`** (default `10`). Each generated field performs one REST
  round trip, so it is charged this complexity instead of `1`; the value is
  configurable because the real cost depends on the endpoint.
- **`graphql_enable_introspection`** (default on). Turning it off hides the
  schema from clients.
- **Request-scoped GET memoisation.** Two fields resolving the same GET URL in
  one GraphQL request share a single REST call. The cache lives on the query
  context, never on the class, so it cannot serve stale data.

### Fixed

- **Session identity is carried into internal requests** through the caller's
  cookie when present, instead of relying on an API key that Redmine ignores
  while the REST API is disabled.
- **The host-application suites run again.** Redmine's `.bundle/config` excludes
  the development and test groups, so the plugin ships `test/run.sh` with its own
  Bundler config. `graphql_schema_test` 10 runs / 322 assertions and the
  functional suite 8 runs / 300 assertions both pass.

- **Schema settings no longer need a restart.** The schema is rebuilt whenever a
  schema-shaping setting, the extension registry or the document changes, so
  mutations, depth, complexity, cost, introspection and type inference take
  effect on the next request.
- **Type inference covers more of the document.** Member endpoints are sampled
  with a real id taken from their collection, nested endpoints borrow the id
  their parameter names, and sampling authenticates as an administrator so
  endpoints behind a permission gate are sampled too.
- **The plugin could not boot.** `init.rb` called `initializer`, which is not part
  of `Redmine::Plugin`; the registration raised `NoMethodError` and no plugin
  code loaded. Replaced with `Rails.configuration.to_prepare`, the seam every
  other plugin in `plugins/` uses.
- **An empty sampling result was cached forever**, which disabled type inference
  permanently after one unlucky boot. An empty result is no longer written or
  trusted.
- The facade no longer answers with a fabricated `{"error": "Rails is not
  available"}` payload; it raises a `NO_RUNTIME` error, so a missing runtime is
  reported as a failure instead of data.
- `UserFacingError` raised inside the executor is no longer re-wrapped as
  `OPERATION_FAILED`, which used to hide the original code.
- `ApiCapability` is the single source of truth for API authentication; the
  GraphQL document no longer claims every route accepts API auth.

### Removed

- `lib/redmine_openapi/graphql/types.rb`, `mutations.rb`, `sources.rb` and the
  whole `sensei/` directory, including the adapter that registered another
  plugin's fields. Extension remains available through
  `RedmineOpenapi::Graphql::Registry`.

## [1.0.1] - 2026-12-08

### Fixed

- **Documentation viewer showed "No API definition provided."** The page passed
  `?spec=` in its own URL, and Swagger UI reads `spec` from
  `window.location.search` as its own configuration, so it replaced the spec
  object with a string and rendered nothing. The iframe also inherited the
  parent query string through `document.write`. The viewer is now a separate
  document at a parameterless URL, `GET /<base>_viewer/<engine>/<version-token>`.
- **Viewer URLs could never route.** The version segment was dotted (`3.1.0`),
  and a Rails dynamic segment never matches a dot. Versions are now addressed by
  dot-free tokens: `303` → 3.0.3, `310` → 3.1.0, `320` → 3.2.0.
- **Invalid and duplicate operations in the generated spec.** Optional Rails
  segments are expanded into one path per combination, glob segments become
  `{name}` parameters, and `operationId` values are unique across the whole
  document.
- **Stale specification cache.** The document was cached with no expiry, so
  newly installed plugins and changed settings never appeared. The cache key is
  now fingerprinted (plugin versions, plugin settings, application title, route
  count) with a 10 minute TTL.
- **Specification and download URLs ignored `Redmine::Utils.relative_url_root`**,
  breaking installations served under a sub-URI.
- **YAML was served as `application/yaml`**, which is not a registered media
  type; it is now `text/yaml`.
- **GraphQL `currentUser` recursed infinitely.** The resolver called a helper
  that resolved the overridden field method again, producing a `SystemStackError`
  reported as "This query is too large to execute."
- **GraphQL complexity exploded on cyclic associations** (`issue → project →
  issues`). Relation fields now declare static costs.
- **README contained a duplicated, stale section** describing the previous
  read-only, non-paginated GraphQL surface.

### Added

- **`view_api_documentation` permission** (global). Gates the documentation UI,
  the viewer, the specification endpoints and GraphQL. Administrators always
  pass; it is granted per role.
- **GraphQL mutation root, opt-in.** `approveProposal`, `rejectProposal` and
  `revertProposal` for `redmine_sensei` proposals, enabled with the
  **Enable GraphQL Mutations** setting (default off, restart required). Every
  mutation requires `review_sensei_proposals` and goes through
  `RedmineSensei::Applier`, so workflow and safe-attribute rules match the web UI.
- **GraphQL extension API** for other plugins:
  `RedmineOpenapi::Graphql::Registry.register_query_field`,
  `register_mutation_field` and `register_type`. Registrations may be made before
  or after the schema is defined; a failing extension is logged and skipped
  instead of breaking boot.
- **GraphQL root fields** `issue(id:)`, `project(id:/identifier:)` and
  `proposals`, plus filtering on `projects` and `issues`.
- **Cursor pagination** for `projects`, `issues` and `proposals`
  (`max_page_size: 100`), replacing the fixed 100-record cap.
- **Dataloader batching** for associations, so listing N issues does not run N
  extra queries.
- **Richer GraphQL types** (`createdOn`, `updatedOn`, `tracker`, `status`,
  `author`, `assignedTo`, `estimatedHours`, …) with `Tracker` and `IssueStatus`
  objects instead of bare integers.
- **Field-level authorization**: `User.mail` and `User.admin` resolve to `null`
  unless the viewer is an administrator or the user themselves.
- **OAuth2 security scheme** in the generated specification, alongside the API
  key, advertised per operation and only on actions that accept API
  authentication. Write operations gain a JSON request body.
- **ETag and `304 Not Modified`** on the specification endpoints.
- **Locales** (`config/locales/en.yml`) for every plugin string.
- **Test suite**: 92 tests — route path conversion, version tokens, document
  builder, extension registry, schema shape, controller and GraphQL behaviour.
- **CI**: Ruby and ERB syntax checks, unit tests and Spectral OpenAPI linting.

### Changed

- `/graphql` and `/graphql_docs` are registered only when GraphQL is enabled, so
  a disabled endpoint is not routable at all.
- A base path that collides with an existing route is rejected in favour of
  `openapi`, and the reserved-segment list is static so the routes file never
  inspects the route table while it is being built.
- GraphQL errors now carry a stable `code` extension (`FORBIDDEN`, `NOT_FOUND`,
  `UNAUTHENTICATED`, `INVALID_INPUT`, `APPLY_FAILED`, `INTERNAL`, …); unexpected
  exceptions are logged and returned as a generic `INTERNAL` error.
- GraphQL limits raised to `max_depth 12` and `max_complexity 500` now that
  relation costs are fixed.
- README rewritten: permissions, configuration, generation rules, viewers,
  GraphQL (including the extension API), security, caching, troubleshooting.

### Removed

- Regular expressions from parsing and sanitisation, in line with the project
  rule that all parsing uses deterministic string operations.
- The `document.write` and Blob-URL viewer plumbing, replaced by the dedicated
  viewer endpoint.

## [1.0.0] - 2026-12-03

### Added

- Dynamic OpenAPI 3.0.3 / 3.1.0 / 3.2.0 specification generated from
  `Rails.application.routes`.
- Swagger UI, RapiDoc and Stoplight Elements viewers, self-hosted under
  `plugin_assets`.
- Read-only GraphQL endpoint (`currentUser`, `projects`, `issues`) and query page.
- Configurable base path, viewer engine, default spec version, plugin-route
  inclusion, GraphQL toggle and login requirement.
