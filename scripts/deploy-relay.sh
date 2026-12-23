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

# Emails about the whole project. The spend cap on Cloud Run is a separate budget, set in the console.
if [ -z "$(gcloud billing budgets list --billing-account="$BILLING_ACCOUNT" --billing-project="$PROJECT" \
    --filter='displayName="Embalse relay"' --format='value(name)')" ]; then
    gcloud billing budgets create --billing-account="$BILLING_ACCOUNT" --billing-project="$PROJECT" \
        --display-name="Embalse relay" --budget-amount=2 --filter-projects="projects/$PROJECT" \
        --threshold-rule=percent=0.5 --threshold-rule=percent=1.0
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
