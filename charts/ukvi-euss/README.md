# ukvi-euss chart

Core Cloud chart for `euss-web-messenger`. Environment values live in [UKHomeOffice/hof-deploy](https://github.com/UKHomeOffice/hof-deploy) under `argocd/*/ukvi-euss/`.

## Pod contract

| Container | Port | Role |
|---|---|---|
| `app` | 8080 | nginx serving the built SPA; `generate-env.sh` writes `env.json` at startup |
| `nginx-proxy` | 10443 | `hof/hof-nginx`: TLS and NAXSI; proxies `/` to `app` and `/log` to `hof-logging-api`. The chart renders `PROXY_SERVICE_HOST`, `PROXY_SERVICE_PORT` and `ADD_NGINX_SERVER_CFG` from `containerPorts`; add extra directives with `nginx.serverConfig`. |
| `hof-logging-api` | 8081 | `/log` and `/health`, structured logs to stdout |

Only the proxy port is exposed through the Service, ingress and network policy. Egress is DNS-only: Genesys is called from the user's browser, not from the pod.

## Runtime configuration

- `EUSS_DEPLOYMENT_ID`, `GENESYS_ENVIRONMENT` and `GOOGLE_TAG_MANAGER_ID` come from the `ukvi-euss-<env>-configmap` AWS Secrets Manager secret through `runtimeConfigSecret`. These values are served to the browser, so the secret must never contain a genuine credential.
- `ENABLE_ANALYTICS` (`runtimeConfig.enableAnalytics`) must be `true` only in prod. The chart rejects any value other than `true`/`false`.
- `LOG_ENDPOINT` defaults to `/log`.

## Scaling

`autoscaling` carries the source HPA intent (2–10 replicas, CPU 50%, memory 70%) and is disabled by default until the Core Cloud HPA contract (WM-P04) is confirmed. When it is enabled, the Deployment omits `spec.replicas` so Argo CD does not fight the HPA.

## Checks

CI uses [test values](ci/test-values.yaml) for linting and rendering. These are not deployment values.

```bash
helm lint charts/ukvi-euss -f charts/ukvi-euss/ci/test-values.yaml
helm template release charts/ukvi-euss -f charts/ukvi-euss/ci/test-values.yaml
helm unittest charts/ukvi-euss
```
