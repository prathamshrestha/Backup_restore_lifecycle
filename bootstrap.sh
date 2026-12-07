#!/usr/bin/env bash
set -euo pipefail

STUDENT_ID="pshrestha49"
CLUSTER_NAME="backup-${STUDENT_ID}"
NAMESPACE="proj5-${STUDENT_ID}"
SECRET_NAME="mysql-secret-${STUDENT_ID}"

echo "=== [1/7] Checking prerequisites ==="
for cmd in docker kind kubectl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: Required command '$cmd' not found in PATH." >&2
    exit 1
  fi
done

echo "=== [2/7] Creating kind cluster '${CLUSTER_NAME}' (if not already present) ==="
if kind get clusters | grep -qx "${CLUSTER_NAME}"; then
  echo "Cluster '${CLUSTER_NAME}' already exists; reusing it."
else
  kind create cluster --config kind-config.yaml
fi

kubectl config use-context "kind-${CLUSTER_NAME}" >/dev/null

echo "=== [3/7] Creating namespace and secret ==="
kubectl apply -f manifests/00-namespace.yaml

if kubectl get secret "${SECRET_NAME}" -n "${NAMESPACE}" >/dev/null 2>&1; then
  echo "Secret '${SECRET_NAME}' already exists; keeping existing password."
else
  if [ -z "${MYSQL_ROOT_PASSWORD:-}" ]; then
    MYSQL_ROOT_PASSWORD="$(dd if=/dev/urandom bs=32 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n' | cut -c1-24)"
  fi
  kubectl create secret generic "${SECRET_NAME}" \
    -n "${NAMESPACE}" \
    --from-literal=MYSQL_ROOT_PASSWORD="${MYSQL_ROOT_PASSWORD}"
  echo "Created secret '${SECRET_NAME}'."
fi

echo "=== [4/7] Applying storage, database, service, and backup CronJob manifests ==="
kubectl apply -f manifests/01-pvcs.yaml
kubectl apply -f manifests/02-seed-configmap.yaml
kubectl apply -f manifests/03-mysql-deployment.yaml
kubectl apply -f manifests/04-mysql-service.yaml
kubectl apply -f manifests/06-backup-cronjob.yaml

echo "=== [5/7] Waiting for MySQL deployment to become ready ==="
kubectl rollout status "deployment/mysql-${STUDENT_ID}" -n "${NAMESPACE}" --timeout=300s

echo "=== [6/7] Running seed Job ==="
kubectl delete job "seed-${STUDENT_ID}" -n "${NAMESPACE}" --ignore-not-found
kubectl apply -f manifests/05-seed-job.yaml
kubectl wait --for=condition=complete "job/seed-${STUDENT_ID}" -n "${NAMESPACE}" --timeout=180s

echo "=== [7/7] Triggering initial backup Job ==="
INIT_BACKUP_JOB="bootstrap-backup-$(date +%s)"
kubectl create job --from="cronjob/backup-${STUDENT_ID}" "${INIT_BACKUP_JOB}" -n "${NAMESPACE}"
kubectl wait --for=condition=complete "job/${INIT_BACKUP_JOB}" -n "${NAMESPACE}" --timeout=180s
kubectl logs "job/${INIT_BACKUP_JOB}" -n "${NAMESPACE}"

echo ""
echo "=== Bootstrap complete ==="
kubectl get pods,pvc,cronjob,jobs -n "${NAMESPACE}"
