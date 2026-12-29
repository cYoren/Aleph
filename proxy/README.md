# Aleph AI proxy and usage counts

Status: current, classified 2026-12-24. Owner: AI proxy deploy and usage counts. Secret values never go in this file, names only. Index: ../docs/README.md.

A Cloudflare Worker that holds the OpenRouter key, so release builds no longer
need `--dart-define=OPENROUTER_API_KEY` (a key compiled into the app can be
pulled out of the binary by anyone).

## Deploy

No GitHub workflow deploys this worker; merge does not publish it. Deploy
from a machine with Cloudflare access after the change is on `main`:

```bash
cd proxy
npx wrangler login                           # once per machine
npx wrangler secret put OPENROUTER_API_KEY   # once, paste the key; never in git
npx wrangler deploy                          # prints https://aleph-ai-proxy.<you>.workers.dev
```

`wrangler deploy` also creates the `LIMITER` and `EVENT_LIMITER` rate-limit
bindings and the `EVENTS` Analytics Engine dataset from `wrangler.toml`. A
missing binding makes the worker answer 503 with
`{"error":"missing_binding","binding":"<name>"}` instead of failing open or
crashing with a generic error.

## Point the app at it

Build with the worker URL instead of the key:

```bash
flutter build ios --release --dart-define=ALEPH_AI_PROXY=https://aleph-ai-proxy.<you>.workers.dev
```

For CI, add the URL as a repository variable `ALEPH_AI_PROXY` and pass it the
same way in the workflow's `flutter build` step.

## Notes

- `ALLOWED_MODELS` in `wrangler.toml` must list every model the app requests;
  anything else is refused with 403. The paid model is deliberately absent
  until purchases are verified on the server.
- The chat request is not forwarded as sent: the worker accepts only
  `model`, `max_tokens`, `temperature`, `reasoning` and exactly two
  `messages` (system then user), rejects extra fields and oversized bodies
  (32 KB), caps `max_tokens` at 4000, and rebuilds the OpenRouter request from
  those validated fields. Released app bodies (fixtures under
  `proxy/fixtures/`, tests in `proxy/worker.test.mjs`) keep working unchanged.
- Rate limit: 10 explain requests per minute per IP. Tune in `wrangler.toml`.
- App attestation is not implemented yet; the rate limit and strict schema are
  the current guard.

## Usage counts

`POST /event` records the opt-in anonymous counts (Settings > Share anonymous
usage counts, off by default) into the `aleph_events` Analytics Engine dataset.
Each point is an event name, interface language, platform and days
since install. There is no install id, so nothing links two events together.
The endpoint is rate-limited at 60 requests per minute per IP (`EVENT_LIMITER`)
and rejects bodies over 1 KB or unknown fields/events.

Run the worker tests with `cd proxy && npm test` (Node's built-in test runner,
no dependencies).

Day-7 retention, roughly: installs are `app_open` points with `double1 = 0`;
returning users on day 7 are `app_open` points with `double1 = 7`.

```sql
SELECT double1 AS day, count() AS opens
FROM aleph_events WHERE blob1 = 'app_open' AND double1 IN (0, 1, 7, 30)
GROUP BY day ORDER BY day
```
