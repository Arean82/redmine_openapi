# Redmine OpenAPI & GraphQL

[![Redmine](https://img.shields.io/badge/Redmine-6.0%2B-b32024?logo=redmine&logoColor=white)](https://www.redmine.org/)
[![Ruby](https://img.shields.io/badge/Ruby-3.3%2B-cc342d?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![OpenAPI](https://img.shields.io/badge/OpenAPI-3.0%20%7C%203.1%20%7C%203.2-6ba539?logo=openapiinitiative&logoColor=white)](https://spec.openapis.org/)
[![GraphQL](https://img.shields.io/badge/GraphQL-Enabled-e10098?logo=graphql&logoColor=white)](https://graphql.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Dynamic **OpenAPI 3.0 / 3.1 / 3.2** specification generator, multi-engine API documentation viewer (**Swagger UI**, **RapiDoc**, **Stoplight Elements**), and **GraphQL** explorer for Redmine core and all installed plugins.

## Contents
- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Configuration](#configuration)
- [Endpoints](#endpoints)
- [GraphQL Usage](#graphql-usage)
- [License](#license)

## Features
- **Dynamic Route Discovery**: Scans `Rails.application.routes.routes` at runtime — Redmine core and any newly installed plugins are automatically documented after restart.
- **OpenAPI 3.0.3 / 3.1.0 / 3.2.0**: Selectable default in Plugin Settings plus a live switcher directly on the docs page.
- **3 Self-Hosted UI Engines**: Switch between **Swagger UI**, **RapiDoc**, and **Stoplight Elements** (100% offline, zero CDN).
- **Configurable Base Path**: Default `/openapi`, `/openapi.json`, `/openapi.yaml` — customizable in Plugin Settings.
- **X-Redmine-API-Key**: Pre-configured in `components.securitySchemes` for interactive testing.
- **GraphQL & Explorer**: Built-in `/graphql` endpoint and `/graphql_docs` browser (`currentUser`, `projects`, `issues`) respecting Redmine visibility permissions.
- **Zero Core Edits**: Pure Redmine plugin — safe for upgrades.

## Requirements
- Redmine `6.0+` (tested on Redmine `7.0+` / Rails `8.1`)
- Ruby `3.3+`
- `graphql` gem (`~> 2.3`, included in `Gemfile`)

## Installation
1. Clone into your Redmine `plugins/` directory:
   ```bash
   git clone https://github.com/Arean82/redmine_openapi.git plugins/redmine_openapi
   ```
2. Install the `graphql` gem and restart Redmine:
   ```bash
   bundle install
   ```
3. Configure under **Administration > Plugins > Redmine OpenAPI & GraphQL > Configure**.

## Configuration

| Setting | Description | Default |
| :--- | :--- | :--- |
| **Documentation UI** | `Swagger UI`, `RapiDoc`, or `Stoplight Elements` | `Swagger UI` |
| **Base Path** | URL prefix for docs, `.json`, and `.yaml` | `openapi` |
| **Default OpenAPI Spec Version** | `3.0.3`, `3.1.0`, or `3.2.0` | `3.1.0` |
| **Include Installed Plugin Routes** | Include routes from other installed plugins | Enabled |
| **Enable GraphQL & GraphiQL Explorer** | Expose `/graphql` and `/graphql_docs` | Enabled |
| **Require Login to View API Docs** | Restrict docs/spec access to authenticated users | Enabled |

## Endpoints

| Endpoint | Description |
| :--- | :--- |
| `GET /<base_path>` | Interactive OpenAPI documentation UI |
| `GET /<base_path>.json` | Dynamic OpenAPI 3.x JSON specification (`?spec=3.0.3\|3.1.0\|3.2.0`) |
| `GET /<base_path>.yaml` | Dynamic OpenAPI 3.x YAML specification |
| `POST /graphql` | GraphQL API endpoint (supports `X-Redmine-API-Key`) |
| `GET /graphql_docs` | Built-in GraphQL query explorer |

## GraphQL Usage
```graphql
{
  currentUser { id login firstname lastname }
  projects(limit: 5) { id name identifier }
  issues(limit: 5) { id subject doneRatio }
}
```

## License
MIT License — see [LICENSE](LICENSE).

## Author
Arean Narrayan ([@Arean82](https://github.com/Arean82))
