# Runbook — Backup & Restore Lifecycle (`pshrestha49`)

Namespace: `proj5-pshrestha49`
Cluster: `backup-pshrestha49`

---

## 1. Bootstrap from Nothing & Verify Health

```bash
chmod +x bootstrap.sh
./bootstrap.sh
```

Verify the cluster, pods, PVCs, and CronJob are healthy:

```bash
kubectl get nodes
kubectl get pods,pvc,cronjob -n proj5-pshrestha49
```

---

## 2. List Current Backups (Newest First with Timestamps)

Mounts `backup-pshrestha49` read-only in a temporary pod and lists `/backups`:

```bash
kubectl run backup-inspector --rm -i --restart=Never -n proj5-pshrestha49 \
  --image=mysql:8.0 \
  --overrides='{"spec":{"containers":[{"name":"backup-inspector","image":"mysql:8.0","command":["ls","-1t","/backups"],"volumeMounts":[{"name":"backups","mountPath":"/backups","readOnly":true}]}],"volumes":[{"name":"backups","persistentVolumeClaim":{"claimName":"backup-pshrestha49"}}]}}'
```

To see file sizes and timestamps as well:

```bash
kubectl run backup-inspector --rm -i --restart=Never -n proj5-pshrestha49 \
  --image=mysql:8.0 \
  --overrides='{"spec":{"containers":[{"name":"backup-inspector","image":"mysql:8.0","command":["ls","-lht","/backups"],"volumeMounts":[{"name":"backups","mountPath":"/backups","readOnly":true}]}],"volumes":[{"name":"backups","persistentVolumeClaim":{"claimName":"backup-pshrestha49"}}]}}'
```

---

## 3. Trigger an Immediate Backup

```bash
kubectl create job --from=cronjob/backup-pshrestha49 manual-backup-1 -n proj5-pshrestha49
kubectl wait --for=condition=complete job/manual-backup-1 -n proj5-pshrestha49 --timeout=120s
kubectl logs job/manual-backup-1 -n proj5-pshrestha49
```

*(If `manual-backup-1` already exists from an earlier run, increment the suffix, e.g. `manual-backup-2`.)*

---

## 4. Inspect Rows in a Backup WITHOUT Restoring It

Set `BACKUP_FILE` to the target `.sql.gz` filename from step 2, then stream `gunzip -c` through `grep INSERT`:

```bash
BACKUP_FILE="mysql-pshrestha49-YYYYMMDD-HHMMSS.sql.gz"
kubectl run backup-peek --rm -i --restart=Never -n proj5-pshrestha49 \
  --image=mysql:8.0 \
  --overrides='{"spec":{"containers":[{"name":"backup-peek","image":"mysql:8.0","command":["bash","-c","gunzip -c /backups/\"$1\" | grep INSERT","--"],"args":["'"$BACKUP_FILE"'"],"volumeMounts":[{"name":"backups","mountPath":"/backups","readOnly":true}]}],"volumes":[{"name":"backups","persistentVolumeClaim":{"claimName":"backup-pshrestha49"}}]}}'
```

Compare these `INSERT` rows against the live `SELECT * FROM records;` output to state **exactly which rows will be missing** after restoring this backup.

---

## 5. Insert a New Dated Row into the Live Database

```bash
kubectl exec -n proj5-pshrestha49 deploy/mysql-pshrestha49 -- \
  bash -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" clo835db -e "INSERT INTO records (student_id, note, added_on) VALUES (\"pshrestha49\", \"demo-live-entry\", \"$(date +%F)\"); SELECT * FROM records ORDER BY id;"'
```

To query current rows without inserting:

```bash
kubectl exec -n proj5-pshrestha49 deploy/mysql-pshrestha49 -- \
  bash -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" clo835db -e "SELECT * FROM records ORDER BY id;"'
```

---

## 6. Run the Restore Job Against a Named Backup

1. **State your prediction out loud first** (which rows exist in the chosen backup vs. which rows will be missing after restore).
2. Swap `BACKUP_FILE` in `manifests/restore-job.yaml`, run the Job, watch logs, and verify with `SELECT`:

```bash
BACKUP_FILE="mysql-pshrestha49-YYYYMMDD-HHMMSS.sql.gz"
sed -i "s|value: \"mysql-pshrestha49-.*\"|value: \"${BACKUP_FILE}\"|" manifests/restore-job.yaml
kubectl delete job restore-pshrestha49 -n proj5-pshrestha49 --ignore-not-found
kubectl apply -f manifests/restore-job.yaml
kubectl wait --for=condition=complete job/restore-pshrestha49 -n proj5-pshrestha49 --timeout=180s
kubectl logs job/restore-pshrestha49 -n proj5-pshrestha49
```

Verify the restored table matches your prediction:

```bash
kubectl exec -n proj5-pshrestha49 deploy/mysql-pshrestha49 -- \
  bash -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" clo835db -e "SELECT * FROM records ORDER BY id;"'
```

---

## 7. Prove Retention Rotation (Keep Last 7)

Run a listing before triggering a new backup (confirm 7 files exist, note the oldest filename):

```bash
kubectl run backup-inspector --rm -i --restart=Never -n proj5-pshrestha49 \
  --image=mysql:8.0 \
  --overrides='{"spec":{"containers":[{"name":"backup-inspector","image":"mysql:8.0","command":["ls","-1t","/backups"],"volumeMounts":[{"name":"backups","mountPath":"/backups","readOnly":true}]}],"volumes":[{"name":"backups","persistentVolumeClaim":{"claimName":"backup-pshrestha49"}}]}}'
```

Trigger a new backup:

```bash
ROTATE_JOB="rotation-test-$(date +%s)"
kubectl create job --from=cronjob/backup-pshrestha49 "${ROTATE_JOB}" -n proj5-pshrestha49
kubectl wait --for=condition=complete "job/${ROTATE_JOB}" -n proj5-pshrestha49 --timeout=120s
```

List again (still 7 files: the oldest file is gone and the newest file is at the top):

```bash
kubectl run backup-inspector --rm -i --restart=Never -n proj5-pshrestha49 \
  --image=mysql:8.0 \
  --overrides='{"spec":{"containers":[{"name":"backup-inspector","image":"mysql:8.0","command":["ls","-1t","/backups"],"volumeMounts":[{"name":"backups","mountPath":"/backups","readOnly":true}]}],"volumes":[{"name":"backups","persistentVolumeClaim":{"claimName":"backup-pshrestha49"}}]}}'
```

---

## 8. Tear Down and Rebuild (Emergency Recovery)

```bash
kind delete cluster --name backup-pshrestha49 && ./bootstrap.sh
```

---

## 9. Daily Row Insert & Manual Dump Evidence

Run this procedure once per day to grow the database and record authentic Git commit evidence:

1. **Insert today's dated row into the live database** (increment the `dayXX` label each day):

```bash
ENTRY_NOTE="day01-entry"
kubectl exec -n proj5-pshrestha49 deploy/mysql-pshrestha49 -- \
  bash -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" clo835db -e "INSERT INTO records (student_id, note, added_on) VALUES (\"pshrestha49\", \"'"${ENTRY_NOTE}"'\", \"$(date +%F)\"); SELECT * FROM records ORDER BY id;"'
```

2. **Take a manual compressed dump into `evidence/weekly-dumps/`:**

```bash
kubectl exec -n proj5-pshrestha49 deploy/mysql-pshrestha49 -- \
  bash -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --add-drop-table clo835db' \
  | gzip > "evidence/weekly-dumps/dump-$(date +%F).sql.gz"
```

3. **Verify the dump contains all inserted rows:**

```bash
gunzip -c "evidence/weekly-dumps/dump-$(date +%F).sql.gz" | grep "INSERT INTO"
```

4. **Sync `manifests/02-seed-configmap.yaml`** by appending the same row with the next sequential `id` so `./bootstrap.sh` restores your full historical data on a clean rebuild:

```sql
    INSERT IGNORE INTO records (id, student_id, note, added_on) VALUES
      (1, 'pshrestha49', 'initial-seed', '2026-11-29'),
      (2, 'pshrestha49', 'day01-entry', '2026-12-06');
```

5. **Commit and push on that day:**

```bash
git add evidence/weekly-dumps/ manifests/02-seed-configmap.yaml
git commit -m "Add ${ENTRY_NOTE} and manual dump ($(date +%F))"
git push
```
