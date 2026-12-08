# PostgreSQL rollout and recovery

Quasar runs PostgreSQL 16 and Zenith runs PostgreSQL 18. Applications connect through Unix sockets as their service users. Use `sudo -u postgres psql -X -d postgres` for cluster administration.

## Before switching a host

1. Take a protected cluster backup from the running generation. Verify that recovery credentials are available off-host.
2. Check for TCP clients, custom roles, membership grants and jobs outside this flake. Sample activity during scheduled jobs as well as normal traffic. The new policy admits the database owner through a same-name socket connection, plus separate rules for the administrator and metrics exporter. Migrate any additional legitimate client first.

   ```sql
   SELECT usename, datname, client_addr, application_name, count(*)
   FROM pg_stat_activity WHERE backend_type = 'client backend' GROUP BY 1, 2, 3, 4;
   SELECT pg_get_userbyid(member) AS member, pg_get_userbyid(roleid) AS granted_role
   FROM pg_auth_members ORDER BY 1, 2;
   ```

3. Switch one host at a time. Schedule a PostgreSQL restart and check application reconnects. On a host with existing data, setup disables the legacy `root` and `yash` database logins, removes cluster administration attributes from managed app owners, and withdraws default public access to their databases. These catalog changes persist across a NixOS generation rollback.

## Check the switched host

```sh
sudo -u postgres psql -X -d postgres -c 'SHOW listen_addresses'
sudo -u postgres psql -X -d postgres -c 'TABLE pg_hba_file_rules'
sudo -u postgres-exporter psql -X -d postgres -c 'SELECT current_user'
systemctl is-active postgresql.target prometheus-postgres-exporter.service
sudo systemctl start restic-backups-postgresql.service
sudo restic-postgresql snapshots --latest 1 --host "$(hostname -s)"
```

Expect an empty listen address, three local peer rules, and a successful connection as `postgres-exporter`. Verify a real application read and write, and check both PostgreSQL entries in Gatus. Each uses the host's existing Prometheus scrape and requires a successful database connection and a healthy exporter.

The nightly Restic job requires a fresh `postgresqlBackup.service` dump and runs a repository check. Zenith retains its existing R2 repository. Quasar uses the `quasar/` prefix in the same bucket and the existing Restic environment. Confirm that Quasar's credentials can write there and that the first snapshot is recoverable.

## Rehearse a restore

Restore the chosen snapshot into a private directory and load its `all.sql` into a fresh, isolated PostgreSQL instance of the same major version. Use `postgres` as the bootstrap superuser and install the source cluster's extensions first. Quasar requires pgvector and VectorChord with the matching preload setting. A full `pg_dumpall` includes a `CREATE ROLE postgres` statement, so replay on a freshly initialized cluster normally reports that this role already exists. Review the restore log for every other error, including grants and extensions.

Verify database owners, a representative application record, the exporter's `pg_monitor` membership and the matching application files. Measure recovery time using the off-host snapshot. [PostgreSQL cluster dumps](https://www.postgresql.org/docs/18/app-pg-dumpall.html)
