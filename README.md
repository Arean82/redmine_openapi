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
| GraphQL | `currentUser`, `projects`, `issues` with visibility filtering and query limits |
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

Read-only by default, permission-gated, and bounded in depth and complexity.

### Root fields (query)

| Field | Arguments | Returns |
| :--- | :--- | :--- |
| `currentUser` | – | `User` or `null` when signed out |
| `projects` | `first`, `after`, `last`, `before`, `status` | `ProjectConnection` (cursor paginated) |
| `issues` | `first`, `after`, `projectId`, `statusId`, `assignedToId`, `trackerId` | `IssueConnection` |
| `issue` | `id` | `Issue` or `null` when not visible |
| `project` | `id` or `identifier` | `Project` or `null` when not visible |
| `proposals` | `first`, `after`, `status`, `projectId` | `ProposalConnection` (only when `redmine_sensei` is installed) |

Pagination is cursor based: pass `first: N` and follow `pageInfo.endCursor` with
`after:`. Page size is capped at 100 per request. Large offsets are never
materialised.

### Mutations (opt-in)

Disabled by default so the endpoint cannot write. Enable with
**Enable GraphQL Mutations** in the plugin settings (restart required). When the
`redmine_sensei` plugin is present, three mutations are exposed:

| Mutation | Arguments | Effect |
| :--- | :--- | :--- |
| `approveProposal` | `id`, `note` | Applies the proposal through `RedmineSensei::Applier` |
| `rejectProposal` | `id`, `note`, `reason` | Rejects a pending proposal; `reason` must be one of `SenseiProposal::REJECTION_REASONS` |
| `revertProposal` | `id`, `note` | Reverts an applied proposal |

Each returns `proposal` and a list of `errors` (`message`, `code`). Every
mutation requires the `review_sensei_proposals` permission on the proposal's
project, and every write goes through the same applier the web UI uses, so
workflow and safe-attribute rules are identical.

```graphql
mutation {
  approveProposal(id: "42", note: "looks right") {
    proposal { id status }
    errors { message code }
  }
}
```

Without the mutation root, a mutation document is rejected by the schema.

### Types

| Type | Fields |
| :--- | :--- |
| `User` | `id`, `login`, `firstname`, `lastname`, `mail*`, `admin*`, `status`, `createdOn`, `lastLoginOn` |
| `Project` | `id`, `name`, `identifier`, `description`, `status`, `isPublic`, `createdOn`, `updatedOn`, `parent`, `issues` |
| `Issue` | `id`, `subject`, `description`, `projectId`, `statusId`, `priorityId`, `doneRatio`, `trackerId`, `authorId`, `assignedToId`, `startDate`, `dueDate`, `estimatedHours`, `createdOn`, `updatedOn`, `project`, `tracker`, `status`, `author`, `assignedTo` |
| `Tracker`, `IssueStatus` | `id`, `name`, (`isClosed`) |
| `Proposal` | `id`, `status`, `outputKind`, `targetType`, `issueId`, `projectId`, `rejectionReason`, `createdOn`, `project`, `issue` |

\* `mail` and `admin` resolve to `null` unless the viewer is an administrator or
the user themselves.

Associations (`issue.project`, `issue.author`, `issue.tracker`, …) are resolved
through a dataloader, so listing N issues does not run N extra queries.

### Extension API

Other plugins add fields and types without editing this plugin:

```ruby
# plugins/my_plugin/init.rb
RedmineOpenapi::Graphql::Registry.register_query_field(:openRisks) do |query_type|
  query_type.field :openRisks, Integer, null: false
  query_type.define_method(:openRisks) { Risk.where(:closed => false).count }
end

RedmineOpenapi::Graphql::Registry.register_mutation_field(:closeRisk) do |mutation_type|
  mutation_type.field :closeRisk, Boolean, null: false
  mutation_type.define_method(:closeRisk) { true }
end

RedmineOpenapi::Graphql::Registry.register_type(RiskType)
```

Registrations are blocks, so they may be made before the schema is defined and
are applied when it is. A registration made after the schema exists is applied
immediately. A failing extension is logged and skipped; it never breaks boot or
the rest of the schema.

Limits: `max_depth 12`, `max_complexity 500`. Permitted failures surface as
GraphQL errors with a `code` extension (`FORBIDDEN`, `NOT_FOUND`,
`UNAUTHENTICATED`, `INVALID_INPUT`, `APPLY_FAILED`, …); any other exception is
logged and returned as a generic `INTERNAL` error.

```graphql
{
  currentUser { id login firstname lastname }
  projects(first: 5) { edges { node { id name identifier } } }
  issues(first: 5) { edges { node { id subject doneRatio project { identifier } } } }
}
```

Authentication is the Redmine session cookie or an API key / OAuth bearer token.
The bundled query page sends the Rails CSRF token; API clients authenticate
without one.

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
| `Field 'approveProposal' doesn't exist` | Mutations disabled | Enable **GraphQL Mutations** and restart |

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
**1.0.1**.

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
