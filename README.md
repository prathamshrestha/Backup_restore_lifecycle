# CLO835 Project 5 — Backup and Restore Lifecycle (`pshrestha49`)

MySQL 8.0 database running in `kind` (`backup-pshrestha49`, namespace `proj5-pshrestha49`) with automated compressed backups via Kubernetes `CronJob` (`*/5 * * * *`, 7-backup retention) and point-in-time restore via a parameterized `Job`.

## Repository Layout

* `kind-config.yaml` — 1 control-plane + 1 worker `kind` cluster (`backup-pshrestha49`)
* `manifests/` — Raw Kubernetes YAML manifests (`Namespace`, `PVCs`, `ConfigMap`, `Deployment`, `Service`, `Seed Job`, `CronJob`, `Restore Job`)
* `bootstrap.sh` — Idempotent clean-host stand-up script
* `runbook.md` — Copy-pasteable operational and live-demo procedures
* `evidence/weekly-dumps/` — Weekly manual database dumps committed over the semester

## Quick Start

```bash
chmod +x bootstrap.sh
./bootstrap.sh
```

See [runbook.md](runbook.md) for all operational procedures (listing backups, inspecting dumps without restoring, inserting rows, restoring, proving rotation, and teardown/rebuild).
