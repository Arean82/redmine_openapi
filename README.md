# Redmine OpenAPI & GraphQL

[![Redmine](https://img.shields.io/badge/Redmine-6.0%2B-b32024?logo=redmine&logoColor=white)](https://www.redmine.org/)
[![Ruby](https://img.shields.io/badge/Ruby-3.3%2B-cc342d?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![OpenAPI](https://img.shields.io/badge/OpenAPI-3.0%20%7C%203.1%20%7C%203.2-6ba539?logo=openapiinitiative&logoColor=white)](https://spec.openapis.org/)
[![GraphQL](https://img.shields.io/badge/GraphQL-Enabled-e10098?logo=graphql&logoColor=white)](https://graphql.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/Arean82/redmine_openapi/actions/workflows/ci.yml/badge.svg)](https://github.com/Arean82/redmine_openapi/actions/workflows/ci.yml)

OpenAPI 3.0 / 3.1 / 3.2 documentation for every route Redmine and its plugins
expose, with three self-hosted viewers and a read-only GraphQL endpoint — all
inside a single Redmine plugin with no core patches.

## Contents

- [Overview](#overview)
- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Permissions](#permissions)
- [Configuration](#configuration)
- [Endpoints](#endpoints)
- [How specifications are generated](#how-specifications-are-generated)
- [Documentation viewers](#documentation-viewers)
- [GraphQL API](#graphql-api)
- [Security](#security)
- [Performance and caching](#performance-and-caching)
- [Troubleshooting](#troubleshooting)
- [Development](#development)
- [Compatibility](#compatibility)
- [Release notes](#release-notes)
- [License](#license)

## Overview

Redmine documents its REST API by hand, and installed plugins usually do not
document theirs at all. This plugin derives a specification from the live Rails
route table instead, so the document always matches what the application can
actually route:

- Core routes and the routes of every installed plugin are discovered at
  request time — no manual maintenance.
- The same data feeds Swagger UI, RapiDoc and Stoplight Elements, all served
  locally (no CDN, no outbound requests).
- A permission gate, per-operation security metadata, caching and conditional
  requests make the result safe and cheap enough to run in production.

## Features

| Area | What you get |
| :--- | :--- |
| Specification | OpenAPI 3.0.3, 3.1.0 and 3.2.0, generated from `Rails.application.routes` |
| Valid paths | Optional Rails segments are expanded, `*glob` segments become `{name}` parameters, every `operationId` is unique |
| Metadata | One tag per controller, per-operation description, path parameters, `200/401/404` responses |
| Security | `X-Redmine-API-Key` and OAuth2 schemes, advertised only on actions that accept API authentication |
| Bodies | JSON request bodies for write operations that accept API authentication |
| Viewers | Swagger UI, RapiDoc, Stoplight Elements — switchable from the page |
| GraphQL | Schema generated from the OpenAPI document: GET operations become queries, writes become mutations |
| Access control | Global `view_api_documentation` permission plus an optional login requirement |
| Delivery | ETag / `304 Not Modified`, fingerprinted cache with a 10 minute TTL |
| Operations | Configurable base path, plugin-route toggle, GraphQL on/off, no core edits |

## Requirements

| Component | Version |
| :--- | :--- |
| Redmine | 6.0 or newer (verified against Redmine 7.0.3 / Rails 8.1) |
| Ruby | 3.3 or newer |
| `graphql` gem | `~> 2.3` (declared in this plugin's `Gemfile`) |

The GraphQL gem is optional at runtime: if it is missing, `/graphql` answers
`503` and the schema file still loads, so Redmine boots normally.

## Installation

1. Copy the plugin into your Redmine `plugins/` directory:

   ```bash
   cd /path/to/redmine   # your Redmine home directory (or cd $REDMINE_HOME)
   git clone https://github.com/Arean82/redmine_openapi.git plugins/redmine_openapi
   ```

2. Install the declared gems and restart Redmine:

   ```bash
   bundle install
   ```

3. Grant the **View API documentation** permission under
   **Administration → Roles** to every role that should reach the documentation.

4. Open **Administration → API Docs (OpenAPI)** and adjust the settings.

## Permissions

| Permission | Scope | Granted in |
| :--- | :--- | :--- |
| `view_api_documentation` | Global (not project scoped) | Administration → Roles |

Administrators always pass the check. Without the permission the documentation
returns `403` for signed-in users and redirects anonymous visitors to the sign-in
form (or answers `401`/`403` for API requests). API-key and OAuth clients need
the permission on their user's role as well.

## Configuration

| Setting | Description | Default | Restart |
| :--- | :--- | :--- | :--- |
| **Documentation UI** | `Swagger UI`, `RapiDoc` or `Stoplight Elements` | `Swagger UI` | – |
| **Base Path** | URL prefix for the UI, viewer, `.json` and `.yaml` endpoints | `openapi` | Yes |
| **Default OpenAPI Spec Version** | `3.0.3`, `3.1.0` or `3.2.0` | `3.1.0` | – |
| **Include Installed Plugin Routes** | Document controllers that belong to plugins | Enabled | – |
| **Enable GraphQL & Query Explorer** | Expose `/graphql` and `/graphql_docs` | Enabled | Yes |
| **Enable GraphQL Mutations** | Add the approve/reject/revert mutation root | Disabled | Yes |
| **Require Login to View API Docs** | Reject anonymous visitors before the permission check | Enabled | – |

Base path and GraphQL routes are read while the route table is built, so those
two settings take effect after a restart. A base path that collides with an
existing route is ignored in favour of `openapi`.

## Endpoints

With the default base path:

| Endpoint | Purpose |
| :--- | :--- |
| `GET /openapi` | Documentation page (`?spec_version=3.0.3\|3.1.0\|3.2.0`, `?ui_engine=swagger\|rapidoc\|elements`) |
| `GET /openapi_viewer/<engine>/<version-token>` | Viewer document embedded by the page (same authorization as the page). Tokens: `303`, `310`, `320` |
| `GET /openapi.json` | OpenAPI JSON document (`?spec=` overrides the version) |
| `GET /openapi.yaml` | OpenAPI YAML document (`?spec=` overrides the version) |
| `POST /graphql` | GraphQL endpoint |
| `GET /graphql_docs` | GraphQL query page |

Version tokens exist because a Rails dynamic segment never matches a dot, so
`/openapi_viewer/swagger/3.1.0` cannot be routed. The mapping is
`303` → 3.0.3, `310` → 3.1.0, `320` → 3.2.0.

The documentation page selects its viewer with `spec_version` and `ui_engine`.
Do not use `?spec=` on that page: Swagger UI interprets `spec`, `url`, `urls`,
`layout`, `filter`, `dom_id`, `presets` and `plugins` from its own query string
as configuration. The page therefore embeds a separate, parameterless viewer
document.

## How specifications are generated

### Route discovery

Every entry of `Rails.application.routes` is inspected. These prefixes are
skipped: `/rails`, `/assets`, `/cable`, `/api_docs`, `/graphql`, the plugin's own
base path and viewer path, and (when the plugin toggle is off) controllers that
ship with a plugin.

### Path templates

Journey syntax is converted to OpenAPI path templates:

| Rails | OpenAPI |
| :--- | :--- |
| `/issues/:id(.:format)` | `/issues/{id}` |
| `/attachments/thumbnail/:id(/:size)` | `/attachments/thumbnail/{id}` **and** `/attachments/thumbnail/{id}/{size}` |
| `/projects/:id/repository/show/*path` | `/projects/{id}/repository/show/{path}` |

Optional groups are expanded into one path per combination (capped at 16), glob
segments become required path parameters, and `.format` is dropped.

### Operations

Each operation carries a `tags` entry, a summary (`controller#action`), a
description with the verb and path, its path parameters and `200/401/404`
responses. `operationId` values are unique across the whole document, including
paths produced by expanding the same route.

### Security

The document declares two schemes:

- `RedmineApiKey` — API key in the `X-Redmine-API-Key` header.
- `Oauth2` — authorization code flow using Redmine's `/oauth/authorize` and
  `/oauth/token` endpoints.

`security` is attached per operation, and only to actions that accept API
authentication (`accept_api_auth`). The requirement is
`[{RedmineApiKey: []}, {Oauth2: []}, {}]`: API key, OAuth2, or no authentication.
HTML views are listed without any security claim, because they authenticate with
the session cookie.

### Request bodies and responses

Write operations that accept API authentication receive an optional
`application/json` request body schema. Their `200` response advertises
`application/json` with an open object schema. Operations that do not accept API
authentication keep description-only responses.

### Document versions

The version is selectable per request. Swagger UI 3.x understands OpenAPI 3.0
only, so the viewer passes it a 3.0.3 copy of a 3.1/3.2 document (the
`jsonSchemaDialect` keyword is removed). RapiDoc and Elements receive the
document as generated.

### Caching and conditional requests

The document is cached for 10 minutes under a key that includes the plugin
versions, the plugin settings, the application title, the route count and the
request host. Installing a plugin or changing settings therefore produces a new
cache entry instead of serving a stale document. The `.json` and `.yaml`
endpoints also send a weak `ETag`, so clients can use `If-None-Match` and get
`304 Not Modified`.

## Documentation viewers

| Engine | Bundled asset | License | Notes |
| :--- | :--- | :--- | :--- |
| Swagger UI | `swagger-ui-bundle.js` 3.51.2 | Apache-2.0 | Renders a 3.0.3 copy |
| RapiDoc | `rapidoc-min.js` 15.0.0 | MIT | Renders 3.0 and 3.1 documents |
| Stoplight Elements | `elements-web-components.min.js` | Apache-2.0 | Renders 3.x documents |

All three load from `plugin_assets` — nothing is fetched from a CDN. The viewer
document is a normal server-rendered page at a parameterless URL, which keeps
`window.location.search` empty for Swagger UI and gives Elements the document
origin it needs.

## GraphQL API

The GraphQL schema is **generated from the OpenAPI document**. Nothing in the
plugin declares an issue, a project or any other model: every field is one
operation of the document, and every resolver calls the REST route that
operation describes.

* Only **API-capable** operations are generated: an action that does not accept
  API-key or OAuth authentication has no operation in the document, so an HTML
  action such as `#new` or `#edit` can never become a field.
* Every **GET** operation becomes a query field.
* Every **POST / PUT / PATCH / DELETE** operation becomes a mutation field.
* Path parameters become required `ID` arguments.
* Query parameters declared by the operation become optional arguments.
* Write operations take an optional `body: JSON` argument.
* Every GET field also takes `params: JSON`, an untyped escape hatch for any
  filter the document does not declare.

Field names come from the operation's `operationId`, so a route
`GET /issues` handled by `issues#index` is `getIssuesIndex`.

```graphql
{
  getIssuesIndex(params: {status_id: "1", limit: 5})
  getProjectsIndex
}
```

Because `REST` is the source, any plugin that adds routes is exposed the moment
its routes exist — no registration, no configuration, nothing to install.

### Read-only mode

Mutations are controlled by **Enable GraphQL Mutations**. When it is off, the
generator produces no mutation root at all, so a `mutation` document is rejected
by the schema.

Every schema-shaping setting — mutations, depth, complexity, rest cost,
introspection, type inference — takes effect on the **next request**. The schema
is rebuilt when the settings, the extension registry or the document change, so
no restart is needed.

### Typed results

Every field returns a real GraphQL type whenever a shape can be read from the
API. Shapes come from **response sampling**, never from a model definition:

1. At boot, each collection GET is requested once, anonymously, and only JSON
   responses are kept.
2. The type descriptor is read off that response — object keys, scalar types,
   list element type. A key the response does not show produces no field.
3. The sampled element type is reused for the operations that act on one member
   of the collection (`GET /issues/{id}`, `POST /issues`, `PUT/PATCH /issues/{id}`).
   `DELETE` is excluded, because its response is normally empty.
4. Anything that cannot be typed safely — a null, a key whose type differs
   between records — collapses to the `JSON` scalar.
5. Shapes are cached in `tmp/redmine_openapi_graphql_shapes.json`, keyed by the
   operation count and the application title. Delete the file to resample.

Sampling covers the whole document, not just top-level lists:

* A member endpoint is sampled with a **real id taken from its collection**.
* A nested endpoint such as `/projects/{project_id}/budget` borrows its value
  from a sampled collection whose last segment matches the parameter name.
* Sampling authenticates with an administrator's API key, so endpoints hidden
  behind a permission gate are sampled too. Only `2xx` JSON responses are used.

**Sampling and the REST API setting.** Internal requests ask for the JSON
representation (`/issues.json`), which Redmine accepts even when
*Administration → Settings → API → Enable REST web service* is off, so the
facade works either way. The setting only affects API-key clients reaching
`/openapi` and `/graphql` directly; the plugin logs one warning at boot when it
is off. Sampling can be given an identity so permission-gated endpoints are sampled too:
set **Sampling API Key** in the plugin settings, or `REDMINE_OPENAPI_SAMPLING_API_KEY`
(which wins), to an administrator's API key. Without it, gated endpoints answer `403`
and keep the `JSON` scalar. The plugin never looks up an account itself — it
names no Redmine model.

### Upstream failures

A field that the endpoint rejects is a failure, never data. Statuses map to
typed GraphQL errors: `401` → `UNAUTHENTICATED`, `403` → `FORBIDDEN`, `404` →
`NOT_FOUND`, `406` → `NOT_ACCEPTABLE`, other non-2xx → `UPSTREAM_<code>`. When
Redmine sends an error message, it is surfaced; nothing else is leaked.

What remains `JSON`: endpoints where no sample could be read at all (no data, a
non-JSON body, `403`, or a parameter with no matching collection), `DELETE`
operations, and every route when **Infer GraphQL Types from API Responses** is
off. That is a documented degradation, not a hidden failure.

### Pagination

A field is paged when the sampled response shows a collection — Redmine's own
list envelope (`{"projects": [...], "total_count": n, "offset": 0, "limit": 25}`)
or a bare JSON array. Such fields take typed `offset` and `limit` arguments, the
same names and semantics as the REST API:

```graphql
{
  getProjectsIndex(offset: 0, limit: 2) {
    totalCount
    offset
    limit
    projects { id name }
  }
}
```

Single-record fields have no paging arguments. Nothing about a route is assumed:
if the response is not a collection, no paging is offered.

### Type names

Generated types are named after the operation that produced them, so
introspection reads clearly: `GeneratedGetProjectsIndex` wraps the response and
`GeneratedGetProjectsIndexProjects` is its element type. A digest suffix is added
only when two different shapes would otherwise claim the same name.

### Limits and cost

`max_depth 12` and `max_complexity 500`, both configurable in the plugin
settings (`graphql_max_depth`, `graphql_max_complexity`).

Every generated field performs one REST round trip, so it is charged
`graphql_rest_cost` complexity (default `10`) instead of `1`. Without that, a
query of a hundred fields would look as cheap as a hundred scalars while causing
a hundred internal requests.

### Introspection

Enabled by default so the schema is discoverable. Turn **Enable GraphQL
Introspection** off to hide the schema from clients; the schema is built at boot,
so a restart is required.

### Duplicate work inside one request

Two fields that resolve the same GET URL in the same GraphQL request share one
REST call. The cache is held on the query context, so it cannot outlive the
request and cannot serve stale data. Mutations are never cached. Permitted failures
surface as GraphQL errors with a `code` extension (`FORBIDDEN`, `NOT_FOUND`,
`UNAUTHENTICATED`, `OPERATION_FAILED`); any other exception is logged and
returned as a generic `INTERNAL` error.

### Authentication

The Redmine session cookie, an API key or an OAuth bearer token. The caller's
identity is carried into the internal REST request, so the route's own
authorization decides what is visible. The bundled query page sends the Rails
CSRF token; API clients authenticate without one.

### Extension API

A plugin that wants a field the document cannot describe — a computed value, a
model with no REST route — registers it instead of editing this plugin:

```ruby
RedmineOpenapi::Graphql::Registry.register_query_field(:myField) do |query_type|
  query_type.field :myField, String, null: false
  query_type.define_method(:myField) { 'ok' }
end
```

`register_mutation_field` and `register_type` work the same way. Registrations
are blocks, so they may be made before the schema is defined and are applied
when it is; a failing extension is logged and skipped, never fatal.

## Security

The document declares two schemes:

- `RedmineApiKey` — API key in the `X-Redmine-API-Key` header.
- `Oauth2` — authorization code flow using Redmine's `/oauth/authorize` and
  `/oauth/token` endpoints.

`security` is attached per operation, and only to actions that accept API
authentication (`accept_api_auth`). The requirement is
`[{RedmineApiKey: []}, {Oauth2: []}, {}]`: API key, OAuth2, or no authentication.
HTML views are listed without any security claim, because they authenticate with
the session cookie.

### Request bodies and responses

Write operations that accept API authentication receive an optional
`application/json` request body schema. Their `200` response advertises
`application/json` with an open object schema. Operations that do not accept API
authentication keep description-only responses.

### Document versions

The version is selectable per request. Swagger UI 3.x understands OpenAPI 3.0
only, so the viewer passes it a 3.0.3 copy of a 3.1/3.2 document (the
`jsonSchemaDialect` keyword is removed). RapiDoc and Elements receive the
document as generated.

### Caching and conditional requests

The document is cached for 10 minutes under a key that includes the plugin
versions, the plugin settings, the application title, the route count and the
request host. Installing a plugin or changing settings therefore produces a new
cache entry instead of serving a stale document. The `.json` and `.yaml`
endpoints also send a weak `ETag`, so clients can use `If-None-Match` and get
`304 Not Modified`.

## Performance and caching

- The specification is cached for 10 minutes and served from a fingerprinted key.
- Document requests are ~1 HTTP request plus cached renders; the page itself no
  longer embeds the JSON.
- Enable `gzip` on the web server in front of Redmine. A plugin initializer runs
  after the Rails middleware stack is built, so `Rack::Deflater` cannot be
  inserted from here; put it in your reverse proxy or in `config/application.rb`.

## Troubleshooting

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| `403` on the documentation | Role lacks `view_api_documentation` | Grant it under Administration → Roles |
| Redirect to sign-in instead of JSON | `Require Login` enabled and the API key's user lacks permission | Grant the permission, or disable the login requirement |
| `404` on `/graphql` | GraphQL disabled when routes were loaded | Enable the setting and restart |
| Base path change has no effect | Routes are built at boot | Restart Redmine |
| `404` on `/openapi_viewer/...` | Dotted version used in the path | Use the token form (`310`), which the page does automatically |
| A plugin's routes are missing | Plugin routes excluded, or cache not yet expired | Enable the plugin toggle, restart, or wait for the TTL |
| Swagger UI shows 3.0.3 while 3.1 is selected | Swagger UI 3.x supports 3.0 only | Use RapiDoc or Elements for 3.1/3.2 |
| `503` from `/graphql` | `graphql` gem not installed | Run `bundle install` |
| `Field 'x' doesn't exist` | Field name differs from the operationId | Introspect `__schema { queryType { fields { name } } }` |
| `mutation` rejected by the schema | Mutations disabled | Enable **GraphQL Mutations** and restart |

## Development

Run the plugin's own suites (no host application needed):

```
ruby test/unit/redmine_openapi/<name>_test.rb
```

Run the suites that need the host application:

```
sh plugins/redmine_openapi/test/run.sh
```

`test/run.sh` points Bundler at `test/bundle_config/config`, because Redmine's
`.bundle/config` excludes the development and test groups; no project file is
modified.

## Development

```
test/
├── test_helper.rb                  Redmine test base + permission helper
├── unit/redmine_openapi/           pure Ruby: route paths, spec version tokens, document
├── functional/                     integration tests through Redmine
└── support/                        sample specification generator
```

```bash
# Unit tests (no Redmine needed)
ruby test/unit/redmine_openapi/route_path_test.rb
ruby test/unit/redmine_openapi/spec_version_test.rb
ruby test/unit/redmine_openapi/spec_builder_test.rb

# Functional tests (host application required)
bundle exec rake redmine:plugins:test NAME=redmine_openapi

# Validate a generated document
ruby test/support/generate_sample_spec.rb > /tmp/openapi.json
npx @stoplight/spectral-cli lint /tmp/openapi.json --fail-severity=warn
```

CI (`.github/workflows/ci.yml`) runs Ruby and ERB syntax checks, the unit tests
and a Spectral lint of a generated document (`.spectral.yaml`).

## Compatibility

| Redmine | Status |
| :--- | :--- |
| 7.0.x | Verified (7.0.3, Rails 8.1) |
| 6.0.x | Targeted by `requires_redmine`; not exercised during development |

## Release notes

The full history is in [CHANGELOG.md](CHANGELOG.md). Current plugin version:
**1.1.0**.

### 1.1.0 — 2026-12-09

Added

- **GraphQL schema generated from the OpenAPI document.** GET operations become
  query fields, writes become mutations; path parameters become required `ID`
  arguments and declared query parameters become optional arguments. The
  hand-written model types, mutations and the plugin-specific adapter are gone,
  so the plugin names no other plugin and no Redmine model.
- **Typed results inferred from real responses.** Collection endpoints are
  sampled once at boot and the shape becomes a real GraphQL object type.
  Unsampled operations keep the `JSON` scalar.
- **Typed `offset`/`limit` pagination** on collection fields, matching Redmine's
  own API contract.
- **Readable generated type names** (`GeneratedGetProjectsIndexProjects`).
- **`graphql_infer_types`** (default on) — switches response sampling off.
- **`graphql_rest_cost`** (default `10`) — a generated field performs a REST
  round trip, so it is charged that complexity instead of `1`.
- **`graphql_enable_introspection`** (default on) — turn off to hide the schema.
- **`graphql_sampling_api_key`** / `REDMINE_OPENAPI_SAMPLING_API_KEY` — optional
  identity for sampling permission-gated endpoints.
- **Request-scoped GET memoisation** — identical GET URLs in one query share one
  REST call.

Changed

- Only API-capable operations are generated, so HTML actions such as `#new` and
  `#edit` can never become fields.
- `graphql_enable_mutations` decides whether a mutation root exists at all.
- Schema-shaping settings take effect on the next request instead of needing a
  restart.

Fixed

- The plugin could not boot: `init.rb` called `initializer`, which
  `Redmine::Plugin` does not define. Replaced with
  `Rails.configuration.to_prepare`.
- Every field returned 406 when the REST API was disabled, because Redmine only
  treats a request as an API request when the format is explicit.
- Upstream failures were returned as successful data instead of typed GraphQL
  errors (`FORBIDDEN`, `NOT_FOUND`, `UNAUTHENTICATED`, `UPSTREAM_<code>`).
- An empty sampling result was cached forever, disabling type inference.
- Session identity was not carried into the internal request.
- A missing Rails runtime is reported as a `NO_RUNTIME` error instead of a
  fabricated `{"error": ...}` payload.
- `UserFacingError` is no longer re-wrapped, so its original code survives.
- API capability is resolved in one place, so the document no longer claims
  every route accepts API authentication.
- Type inference samples member endpoints (with a real id), nested endpoints
  (using the id their parameter names) and permission-gated endpoints.
- The host-application suites could not run; `test/run.sh` now runs them.

### 1.0.1 — 2026-12-08

Fixed

- The documentation viewer rendered "No API definition provided." when the page
  carried `?spec=`, because Swagger UI reads that parameter as its own
  configuration. The viewer is now a separate document at a parameterless URL.
- Viewer URLs could not route: a dotted version never matches a Rails dynamic
  segment. Versions use dot-free tokens (`303`, `310`, `320`).
- Duplicate `operationId` values and invalid path templates (optional groups,
  globs) in the generated specification.
- The specification cache never expired, so newly installed plugins and changed
  settings never appeared.
- Specification and download URLs ignored `relative_url_root`.
- YAML was served as `application/yaml`.
- GraphQL `currentUser` recursed infinitely; GraphQL complexity exploded on
  cyclic associations.

Added

- Global `view_api_documentation` permission.
- Opt-in GraphQL mutations (`approveProposal`, `rejectProposal`,
  `revertProposal`) with the `review_sensei_proposals` gate.
- GraphQL extension API for other plugins
  (`RedmineOpenapi::Graphql::Registry`).
- GraphQL `issue`, `project` and `proposals` root fields, cursor pagination,
  dataloader batching, richer types and field-level authorization.
- OAuth2 security scheme and JSON request bodies in the generated specification.
- `ETag` / `304` on the specification endpoints.
- Locales, 92 tests, and CI with Spectral OpenAPI linting.

Removed

- Regular expressions from parsing and sanitisation.
- The `document.write` / Blob-URL viewer plumbing.

### 1.0.0 — 2026-12-03

First release: dynamic OpenAPI 3.0.3 / 3.1.0 / 3.2.0 generation, three
self-hosted viewers, a read-only GraphQL endpoint and query page, and plugin
settings.

## License

MIT — see [LICENSE](LICENSE). Bundled third-party assets and their licenses are
listed in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

## Author

Arean Narrayan ([@Arean82](https://github.com/Arean82))
