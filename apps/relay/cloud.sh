#!/usr/bin/env sh
# Hosted signing on Google Cloud Run (HOSTING.md, "Cloud Run"). ./cloud.sh documenso | relay
# Always Mads's personal Google Cloud: gcloud configuration "capfolder" (madskbsp@gmail.com), never the default one
# (that's the ComparaJá work account). SIGN_URL=https://… ./cloud.sh … points both at another signing address.
set -eu
cd "$(dirname "$0")"
export CLOUDSDK_ACTIVE_CONFIG_NAME=capfolder
[ "$(gcloud config get account 2>/dev/null)" = madskbsp@gmail.com ] &&
  [ "$(gcloud config get project 2>/dev/null)" = capfolder-signing ] ||
  { echo "The gcloud configuration capfolder must be madskbsp@gmail.com, project capfolder-signing." >&2; exit 1; }
R=europe-west1
SA=capfolder-signing.iam.gserviceaccount.com
DOCUMENSO=https://documenso-440710984755.$R.run.app
SIGN_URL=${SIGN_URL:-https://sign.capfolder.com}
# secrets: one env file per service in Secret Manager (6 versions are free), plain settings as env vars
RELAY_RUN="--command=node --set-secrets=/secrets/env/relay.env=relay-env:latest --service-account=capfolder-relay@$SA"
RELAY_ENV="DOCUMENSO_URL=$DOCUMENSO,DOCUMENSO_PUBLIC_URL=$SIGN_URL"

case "${1:-}" in
  documenso)
    # instance-based billing (--no-cpu-throttling): Documenso sends its emails in background jobs after the request
    gcloud run deploy documenso --image=docker.io/documenso/documenso:v2.18.0 --region=$R \
      --service-account=documenso@$SA --allow-unauthenticated \
      --port=3000 --cpu=1 --memory=1Gi --no-cpu-throttling --cpu-boost --min-instances=0 --max-instances=1 --timeout=300 \
      --command=sh --args="-c,set -a; . /secrets/env/documenso.env; set +a; exec sh start.sh" \
      --set-secrets=/secrets/env/documenso.env=documenso-env:latest,/secrets/cert/cert.p12=documenso-cert:latest \
      --set-env-vars="NEXT_PUBLIC_WEBAPP_URL=$SIGN_URL,NEXT_PRIVATE_INTERNAL_WEBAPP_URL=http://localhost:3000,NEXT_PUBLIC_DISABLE_SIGNUP=true,NEXT_PRIVATE_SMTP_TRANSPORT=smtp-auth,NEXT_PRIVATE_SMTP_HOST=smtp.resend.com,NEXT_PRIVATE_SMTP_PORT=465,NEXT_PRIVATE_SMTP_SECURE=true,NEXT_PRIVATE_SMTP_USERNAME=resend,NEXT_PRIVATE_SMTP_FROM_NAME=Capfolder signing,NEXT_PRIVATE_SMTP_FROM_ADDRESS=signing@capfolder.com,NEXT_PRIVATE_SIGNING_LOCAL_FILE_PATH=/secrets/cert/cert.p12" ;;
  relay)
    # request-based billing; one instance at most, because the fair-use counts are a file in the bucket (data/)
    # shellcheck disable=SC2086
    gcloud run deploy relay --source=. --region=$R --allow-unauthenticated $RELAY_RUN \
      --cpu=1 --memory=512Mi --min-instances=0 --max-instances=1 --timeout=300 \
      --args=--env-file=/secrets/env/relay.env,--experimental-strip-types,--no-warnings,src/server.ts \
      --clear-volume-mounts --clear-volumes \
      --add-volume="name=data,type=cloud-storage,bucket=capfolder-signing-relay-data,mount-options=uid=1000;gid=1000" \
      --add-volume-mount=volume=data,mount-path=/app/data \
      --set-env-vars="$RELAY_ENV,SMTP_HOST=smtp.resend.com,SMTP_PORT=465,SMTP_SECURE=true,SMTP_USER=resend,SMTP_FROM=Capfolder <signing@capfolder.com>,TRUST_PROXY=true,RELAY_PER_EMAIL_MONTH=5,RELAY_TOTAL_DAY=20,RELAY_PLANS_FILE=/app/data/plans.json,PURGE_TIMER=off"
    # the daily purge job runs the same image (Cloud Scheduler "purge-daily" starts it)
    IMAGE=$(gcloud run services describe relay --region=$R --format='value(spec.template.spec.containers[0].image)')
    # shellcheck disable=SC2086
    gcloud run jobs deploy purge --image="$IMAGE" --region=$R $RELAY_RUN --cpu=1 --memory=512Mi \
      --max-retries=1 --task-timeout=600 \
      --args=--env-file=/secrets/env/relay.env,--experimental-strip-types,--no-warnings,src/purge.ts \
      --set-env-vars="$RELAY_ENV" ;;
  *) echo "usage: ./cloud.sh documenso | relay" >&2; exit 1 ;;
esac
