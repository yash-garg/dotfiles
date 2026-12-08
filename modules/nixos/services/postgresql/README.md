# PostgreSQL rollout and recovery

Quasar and Zenith target PostgreSQL 19. The previous generation used PostgreSQL 16 on Quasar and 18 on Zenith. Applications connect through Unix sockets as their service users. Use `sudo -u postgres psql -X -d postgres` for cluster administration.

## Migrate an existing cluster to 19

1. Rehearse the restore from an off-host backup and run the application checks for that host. Record the source server version, data directory, database locales, tablespaces and installed extensions. Quasar needs pgvector and VectorChord. [Application compatibility and restore checks](pg19-compatibility.md)
2. Build the new server alongside the running generation. From this checkout on the target host, run the following command to obtain the PG19 package with that host's extensions.

   ```sh
   nix build --print-out-paths --out-link ./postgres19 ".#nixosConfigurations.$(hostname -s).config.services.postgresql.finalPackage"
   ```

3. At cutover, stop application writes and background workers. Keep them stopped through the final dump, restore and switch. Use the new package's `pg_dumpall` against the **old** server and protect the dump as a database backup. Preserve the source cluster and application files.
4. As `postgres`, initialize a staging directory such as `/var/lib/postgresql/.restore-19` with the source encoding and locale settings. Start the packaged `postgres` on a private Unix socket with TCP disabled. On Quasar preload `vchord.so`. Restore the final dump using the PG19 `psql` pointed at the staging socket. Check the restore log, owners, row counts and extension versions. Use separate restore locations for any custom tablespaces.
5. Stop the staging server cleanly. Move the verified directory to `/var/lib/postgresql/19` on the same filesystem while that destination is absent. Switch to the new NixOS generation and verify the server version and data directory before reopening writes. Once writes resume, returning to the old cluster requires reconciling those writes. [PostgreSQL major upgrade guide](https://www.postgresql.org/docs/19/upgrading.html)

The NixOS switch checks the target's `PG_VERSION` before stopping services. PostgreSQL repeats the check before initialization on boot. An existing versioned cluster beside an uninitialized target blocks startup. A fresh host can initialize normally. The check reads the version marker, so keep the restore in its staging directory until data verification is complete.

### Zenith's Authelia database

Zenith now uses the nixpkgs release of Authelia with LDAP and passkeys. Version 4.39.28 uses application schema 29. The former development build could migrate the database as far as 34. A PostgreSQL dump and restore preserves the application schema version. Before switching an existing Zenith installation, check the latest migration in `authelia-main`.

```sh
sudo -u postgres psql -X -d authelia-main -c 'SELECT version_after, applied FROM migrations ORDER BY id DESC LIMIT 1'
```

If the result is above 29, rehearse the Authelia downgrade on a restored copy. Use the **previous development binary**, the original storage encryption key and the restored database address. Its `storage migrate down --target 29` command reverses the newer migrations and requires explicit confirmation of data loss. These migrations remove external Google identity links, recovery codes and newer session or replay-protection records. Verify an LDAP and passkey login with a test account before scheduling the cutover. For the final migration, stop Authelia, take a fresh backup and use the rehearsed procedure before starting the release binary. An existing schema at 29 can use the release directly. [Previous build's migration command](https://github.com/authelia/authelia/blob/f3414f7c102d537750ba076dff8e17f5ff00aaa8/docs/content/reference/cli/authelia/authelia_storage_migrate_down.md) · [Downgrade scripts](https://github.com/authelia/authelia/tree/f3414f7c102d537750ba076dff8e17f5ff00aaa8/internal/storage/migrations/postgres)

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
sudo -u postgres psql -X -d postgres -c 'SHOW server_version' -c 'SHOW data_directory'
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

Restore the chosen snapshot into a private directory and load its `all.sql` into a fresh, isolated PostgreSQL instance. Use the source major for a recovery drill or PG19 for an upgrade rehearsal. Use `postgres` as the bootstrap superuser and install the source cluster's extensions first. Quasar requires pgvector and VectorChord with the matching preload setting. A full `pg_dumpall` includes a `CREATE ROLE postgres` statement, so replay on a freshly initialized cluster normally reports that this role already exists. Review the restore log for every other error, including grants and extensions.

Verify database owners, a representative application record, the exporter's `pg_monitor` membership and the matching application files. Measure recovery time using the off-host snapshot. [PostgreSQL cluster dumps](https://www.postgresql.org/docs/18/app-pg-dumpall.html)
