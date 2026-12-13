# Personal Financial

React SPA for personal finance tracking. Talks to its backend (`../personal_financial_backend`, Haskell) over a cookie-based session.

```bash
npm install
npm run dev
```

In development, auth is mocked — sign in with `demo@example.com` / `password123`.

See [CLAUDE.md](./CLAUDE.md) for stack, structure, backend contract and current status.

## Run everything locally

From the repository root (or via `npm run stack:start|status|stop`):

```bash
../scripts/dev-stack.sh start     # the backend and this app (see ../CLAUDE.md)
../scripts/dev-stack.sh status
../scripts/dev-stack.sh stop
```

## Deploy to Google Cloud Run

Builds the React SPA and the Haskell backend into a single container (default region `europe-west1`) backed by Supabase PostgreSQL:

```bash
../scripts/deploy-gcp.sh setup    # one-time: enable APIs, Artifact Registry repo & IAM
../scripts/deploy-gcp.sh deploy   # build SPA + Cloud Build image + deploy to Cloud Run
```
