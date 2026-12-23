# 5. Reach SAIH through a relay in Madrid

**Status:** Accepted, 23 December 2026. Refines [ADR 1](0001-github-actions-and-firestore.md).

## Context

On 22 December 2026, between 10:35 and 11:35 UTC, `saihtajo.chtajo.es` stopped accepting connections from abroad. GitHub's runners time out while connecting. Probes on 22 and 23 December connected from Spain and Portugal, data centres included, and from none of the other countries tried. The site itself works and its replies haven't changed.

## Decision

A small Cloud Run service in Google's Madrid region (`europe-southwest1`) passes the backend's requests on to SAIH. GitHub Actions still does the rest. With `SAIH_RELAY_URL` set, `httpFetcher` uses the relay; without it, it asks SAIH directly, which is what a Mac in Spain wants.

- The code is `backend/relay/`, with no dependencies. `scripts/deploy-relay.sh` creates and updates it.
- It reaches only the SAIH pages the backend reads. It keeps the backend's `User-Agent`, so SAIH still sees who is asking.
- Cloud Run accepts only the ingest's service account, with the key GitHub already holds.

## Cost

Cloud Run needs a billing account, which ADR 1 avoided. These limits make up for it:

- The relay has its own project. Firestore stays on Spark, and a cap or billing problem in the relay can't stop the apps reading data.
- A [spend cap budget](https://docs.cloud.google.com/billing/docs/how-to/budgets-spend-caps) of 2 a month on Cloud Run pauses the service when reached. It isn't instant, so a small overrun is possible. It covers Cloud Run only.
- A second budget emails at 1 and 2 for the whole project, including the builds and the stored image, which the cap doesn't cover.
- At most one instance runs, and none while idle.

About 6,000 requests a month should fit in the free tier.

## Alternatives

- **A Mac at home:** it isn't always on.
- **AWS Lambda in Aragón:** also connects, but needs a new account.
- **Oracle Cloud in Madrid:** also connects, but it is a server to maintain, and idle free ones can be reclaimed.

## Consequences

- One more piece to keep running. If it fails, the heartbeat's email arrives once the reading is over 3 hours old.
- If SAIH accepts foreign connections again, delete the `SAIH_RELAY_URL` variable and the project.
