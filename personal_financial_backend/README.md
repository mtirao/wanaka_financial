# wanaka-personal-financial-backend

Single Haskell (Servant + Warp + hasql/Rel8) backend for the Wanaka Personal Financial app: cookie sign-in, profile, assets and debts with dated valuations, daily expenses, preferences, exchange rates and net worth. It replaces wanaka_bff, wanaka_authentication, wanaka_profiles and wanaka_financial.

```bash
createdb wanaka_personal_financial
cp application.conf.example application.conf        # set the DB user/password
stack build
stack exec wanaka-personal-financial-backend -- migrate up
stack exec wanaka-personal-financial-backend -- user add you@example.com   # or invite create/send
stack exec wanaka-personal-financial-backend        # http://localhost:4000, API under /api
```

See [CLAUDE.md](CLAUDE.md) for the API, auth model and conventions; `openapi.json` is the generated spec.
