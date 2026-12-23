#!/bin/bash
# Creates or updates the SAIH relay on Cloud Run in Madrid (docs/decisions/0005-saih-relay-in-madrid.md).
#
#   gcloud config configurations create embalse --no-activate   # once
#   gcloud auth login --configuration=embalse                    # with the personal account
#   BILLING_ACCOUNT=XXXXXX-XXXXXX-XXXXXX scripts/deploy-relay.sh
#
# It always uses the gcloud configuration "embalse", never the active one. The relay has its own project,
# so that a spend cap or a billing problem there can't touch Firestore. Safe to re-run.
set -euo pipefail

export CLOUDSDK_ACTIVE_CONFIG_NAME=embalse CLOUDSDK_CORE_DISABLE_PROMPTS=1
PROJECT="${PROJECT:-embalse-san-juan-relay}"
FIREBASE_PROJECT=embalse-san-juan
REGION=europe-southwest1
: "${BILLING_ACCOUNT:?Set BILLING_ACCOUNT (gcloud billing accounts list --configuration=embalse)}"
cd "$(dirname "$0")/.."

echo "Account: $(gcloud config get-value account 2>/dev/null)"
caller="$(gcloud iam service-accounts list --project "$FIREBASE_PROJECT" \
    --filter='email~^firebase-adminsdk' --format='value(email)')"
[ "$(wc -w <<<"$caller")" -eq 1 ] || { echo "Expected one firebase-adminsdk account, got: $caller" >&2; exit 1; }

gcloud projects describe "$PROJECT" >/dev/null 2>&1 || gcloud projects create "$PROJECT" --name="Embalse SAIH relay"
gcloud billing projects link "$PROJECT" --billing-account="$BILLING_ACCOUNT" >/dev/null
gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com \
    billingbudgets.googleapis.com --project "$PROJECT"

# Emails about the whole project. The spend cap on Cloud Run is a separate budget, below.
# On a new project the owner's permissions take a moment to arrive, so the first read is retried.
for try in 1 2 3 4 5 6; do
    budget="$(gcloud billing budgets list --billing-account="$BILLING_ACCOUNT" --billing-project="$PROJECT" \
        --filter='displayName="Embalse relay"' --format='value(name)' 2>/dev/null)" && break
    [ "$try" -lt 6 ] || { echo "Can't read the budgets of $BILLING_ACCOUNT" >&2; exit 1; }
    sleep 10
done
if [ -z "$budget" ]; then
    gcloud billing budgets create --billing-account="$BILLING_ACCOUNT" --billing-project="$PROJECT" \
        --display-name="Embalse relay" --budget-amount=2 --filter-projects="projects/$PROJECT" \
        --threshold-rule=percent=0.5 --threshold-rule=percent=1.0
fi

# The spend cap: pauses Cloud Run in this project for the rest of the month at 2 (gcloud has no command for it).
# 152E-C115-5142 is Cloud Run.
budgets_api="https://billingbudgets.googleapis.com/v1/billingAccounts/$BILLING_ACCOUNT/budgets"
api() { curl -sS --fail-with-body -m 30 -H "Authorization: Bearer $(gcloud auth print-access-token)" \
    -H "x-goog-user-project: $PROJECT" -H "Content-Type: application/json" "$@"; }
budgets="$(api "$budgets_api")"
if ! grep -q '"Embalse relay cap"' <<<"$budgets"; then
    api -X POST "$budgets_api" -d '{
        "displayName": "Embalse relay cap",
        "budgetFilter": {"projects": ["projects/'"$PROJECT"'"], "services": ["services/152E-C115-5142"],
            "creditTypesTreatment": "EXCLUDE_ALL_CREDITS", "calendarPeriod": "MONTH"},
        "amount": {"specifiedAmount": {"units": "2"}},
        "thresholdRules": [{"thresholdPercent": 0.5}, {"thresholdPercent": 0.8}, {"thresholdPercent": 1.0}],
        "notificationsRule": {"enableProjectLevelRecipients": true},
        "spendCap": {"inputState": "CONFIGURED"}}'
fi

number="$(gcloud projects describe "$PROJECT" --format='value(projectNumber)')"
gcloud projects add-iam-policy-binding "$PROJECT" --condition=None --format=none \
    --member="serviceAccount:$number-compute@developer.gserviceaccount.com" --role=roles/run.builder
# The relay runs as an account with no permissions at all.
runner="saih-relay@$PROJECT.iam.gserviceaccount.com"
gcloud iam service-accounts describe "$runner" --project "$PROJECT" >/dev/null 2>&1 ||
    gcloud iam service-accounts create saih-relay --project "$PROJECT"

gcloud run deploy saih-relay --project "$PROJECT" --region "$REGION" --source backend/relay \
    --service-account "$runner" --no-allow-unauthenticated \
    --min-instances 0 --max-instances 1 --concurrency 4 --cpu 1 --memory 256Mi --timeout 30
gcloud run services add-iam-policy-binding saih-relay --project "$PROJECT" --region "$REGION" --format=none \
    --member="serviceAccount:$caller" --role=roles/run.invoker

url="$(gcloud run services describe saih-relay --project "$PROJECT" --region "$REGION" --format='value(status.url)')"
echo "ok    $url"
echo "Next: gh variable set SAIH_RELAY_URL --repo lucferbux/embalse-san-juan --body '$url'"
