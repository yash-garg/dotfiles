# PostgreSQL on Quasar and Zenith

Applications connect over Unix sockets as their database owners. Open an administrative session with `sudo -u postgres psql -X -d postgres`. These queries show the active cluster and peer authentication rules.

```sql
SHOW server_version;
SHOW data_directory;
SHOW listen_addresses;
TABLE pg_hba_file_rules;
```

`listen_addresses` should be empty. Gatus checks each host’s PostgreSQL exporter and its connection to the database.

## Backup and recovery

The nightly Restic job requires a fresh `postgresqlBackup.service` dump and archives `all.sql`. Zenith uses the root of the PostgreSQL bucket and Quasar uses the `quasar/` prefix. Run this command to see the latest snapshot for the current host.

```sh
sudo restic-postgresql snapshots --latest 1 --host "$(hostname -s)"
```

1. Restore the snapshot to a private directory. Initialize an isolated cluster with the source PostgreSQL major version, encoding and locale. Install the matching extensions first. Quasar needs pgvector and VectorChord with `vchord.so` preloaded.
2. Load `all.sql` as `postgres` through the isolated cluster’s socket. Review the restore log. A full cluster dump includes `CREATE ROLE postgres`, so the bootstrap role may already exist. [PostgreSQL cluster dumps](https://www.postgresql.org/docs/current/app-pg-dumpall.html)
3. Verify database ownership, a representative application record, and the exporter’s `pg_monitor` membership. Restore matching application files where needed before testing reads and writes.

The NixOS switch and boot checks read `PG_VERSION`. If an older cluster exists, stage and verify the replacement before moving it to the configured data directory with both clusters stopped.
