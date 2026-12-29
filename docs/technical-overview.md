# Web Messengers — Technical Overview

This document provides a developer-focused, end-to-end technical overview of the `euss-web-messenger` project: key dependencies and versions, how environment configuration flows from the container into the built SPA, how to run locally and in Docker, the project layout, and how errors are surfaced/handled.

## Quick summary

- Single Page Application built with React (client-side only).
- Bundled with Vite for development and production builds.
- Production artifact is a static site served by nginx; runtime env values are injected into an `env.json` at container start.
- Tests use Jest and React Testing Library.
- Integrates with Genesys Cloud Platform through the use of the core [hof-genesys-chat-component](https://www.npmjs.com/package/hof-genesys-chat-component).

## Key libraries

Dependencies (important ones):

- react
- react-dom
- react-router
- govuk-frontend
- js-cookie

Dev dependencies (testing / tooling highlights):

- vite
- jest
- @testing-library/react
- babel-jest
- eslint
- prettier

Note: for a full list of versions see [package.json](../package.json) at the repository root.

## How environment configuration works

- During build the project is bundled with Vite and the static assets are written to `dist/`.
- The runtime configuration is provided by an `env.json` file that the app fetches at startup. This file is copied into the final nginx image and created at container start by `generate-env.sh`.
- `src/env-bootstrap.js` loads `env.json` with a fetch call and exposes a `getEnvValueByKey(key)` accessor used throughout the app (for example, `config.js` reads the deployment IDs and the logging endpoint).
- The `generate-env.sh` script writes the `env.json` from environment variables (see `Dockerfile` which copies the script and runs it as part of the container CMD). This pattern allows different deployments (k8s, docker) to set environment variables and have the static SPA pick them up at runtime.

> NOTE: because the application is bundled by Vite and served statically, the standard use of `.env` cannot be used to load environment config at runtime. The standard `.env` can be used during local development, but this cannot be used in a production build. That's why an approach to use a similar `env.json` file has been taken to ensure dynamic loading of environment config can still be done at runtime.

Files involved:

- `generate-env.sh` — builds `/usr/share/nginx/html/env.json` from runtime environment variables.
- `nginx/app.conf` and `nginx/nginx.conf` — static file serving and health endpoint configuration.
- `src/env-bootstrap.js` — client-side loader that fetches `env.json` before bootstrapping the React app.
- `config.js` — exports app-level config values using `getEnvValueByKey()`.

## Project layout (high level)

- docs/                  — project documentation
- public/                — static assets copied to built site
- src/                   — application source
  - index.js             — bootstraps the app: loads env, selects service and renders React tree
  - App.js               — top-level routes (eta, cookies, accessibility)
  - env-bootstrap.js     — loads `env.json` and exposes `getEnvValueByKey`
  - components/          — UI components and layout
  - styles/              — SCSS and govuk-frontend styles
- nginx/                 — nginx config used in production image
- generate-env.sh        — writes `env.json` from runtime env vars
- Dockerfile             — multi-stage build and production image
- package.json           — build/test scripts and deps

Core runtime flow:

1. Browser requests app -> nginx serves index.html.
2. `index.js` (client) calls `loadEnvironmentConfig()` to fetch `env.json`.
3. After env loaded, React app is mounted. Components call `getEnvValueByKey()` (via `config.js`) to obtain deployment IDs, Genesys environment and the logging endpoint.
4. Conversation provider exposes a conversation id to the child components and utilities.

## Error handling and logging

Runtime errors are handled at a few layers:

- Env load failure: `src/env-bootstrap.js` will throw an Error if fetching `env.json` fails (it checks `res.ok`). That prevents the app from bootstrapping; a hosting/container orchestration system should ensure `env.json` exists (the Docker CMD runs `generate-env.sh` to create it).

- Logging: `config.js` reads `LOG_ENDPOINT`. The browser sends logs to the [hof-logging-api](https://github.com/UKHomeOffice/hof-logging-api) `/log` endpoint so the hosting platform can collect them.

## Testing and linting

- Run unit tests: `yarn test` (uses Jest and coverage reporting).
- Lint: `yarn lint` and `yarn lint:fix`.

## Build & Deployment

Core Cloud deploys the [`ukvi-euss` chart](../charts/ukvi-euss/README.md), copied from ETA. The pod runs the SPA nginx on `8080`, the `hof/hof-nginx` TLS/NAXSI proxy on `10443` and `hof/hof-logging-api` on `8081`; only `10443` is exposed and the proxy routes same-origin `/log` to the logger. Environment values, including image pins, proxy settings and ingress, live in `hof-deploy`. Do not carry over ACP's `ENABLE_UUID_PARAM`, `PORT_IN_HOST_HEADER`, `ERROR_REDIRECT_CODES` or `/public` location.

Core Cloud CI follows the ETA workflows. For PRs targeting `main` and pushes to `main` or `CCL-*`, app CI runs Yarn lint, audit and unit tests, and chart CI lints, renders, unit-tests and packages `charts/ukvi-euss`. Jest still generates coverage; publishing coverage to Sonar is deferred and is not a Core Cloud release gate. The package-security workflow is unchanged. ACP build and deployment remain on `master` only.

The shared Core Cloud `build-scan-push@1.5.3` publishes `pr-<number>-<head-sha>` to notprod ECR and the full commit SHA to prod ECR on pushes to `main`, without a `latest` tag. The shared workflow checks out GitHub's PR merge ref for PR builds and rebuilds at the push step after Trivy passes. Before merging the first release build, confirm the ECR repositories, OIDC roles and CI secrets are configured. After the first successful `main` run, record the run link, chart revision, image SHA and ECR digest.

Leave `CC_UAT_PROMOTION_ENABLED` unset until the first replicated `main` SHA is verified and `argocd/notprod/uat/ukvi-euss/values.yaml` is merged in `hof-deploy`. Then configure the two GitHub App credentials in the workflow and set the repository variable to `true`. Promotion applies only to a successful `main` release and waits for replication before opening a UAT update.

### Nonprod Playwright

ETA has no nonprod Playwright workflow to copy. Before making Playwright a required check, prove the PR environment and the approved runner under EWB-59. The check must reject staging and production targets and verify the approved nonprod Genesys deployment before running the suite.

### Keeping `main` in sync

The EUSS release owner coordinates a reviewed `master`-to-`main` merge weekly and before every staging or production pin and the DNS switch. Use a merge commit (not squash, rebase or cherry-pick) so Git records the ACP ancestry. Keep `.drone.yaml`, `kube/`, `bin/clean_up.sh`, `bin/deploy.sh`, `bin/generate_github_app_token.sh`, `bin/publish_e2e_test_report.sh`, `bin/sanity_check_build.sh` and `sonar-project.properties` absent: resolve modify/delete conflicts in favour of deletion and review the resulting tree for any newly added ACP-only paths. Keep the package-security workflow and shared application files.

GitHub merge commits were disabled at the split baseline. An authorised repository owner must agree and enable a reviewed merge route that preserves both parents and satisfies the branch rules before the first sync.

After merging, run `gh api repos/UKHomeOffice/euss-web-messenger/compare/main...master --jq .ahead_by`. A nonzero result means ACP commits are missing from `main`; resolve that before pinning or switching DNS.

## Useful scripts (from package.json)

- `yarn dev` — vite dev server on port 3000
- `yarn build` — vite build (production)
- `yarn test` — run Jest tests with coverage

## Key files

- `src/index.js` — bootstrap + env loading
- `src/env-bootstrap.js` — env loading & accessor
- `config.js` — mapping of runtime values and the `LOG_ENDPOINT`
- `generate-env.sh` and `nginx/app.conf` — runtime env injection and nginx configuration

