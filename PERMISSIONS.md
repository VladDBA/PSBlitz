# PSBlitz Minimum Permissions

PSBlitz loads the First Responder Kit procedures ([sp_Blitz](https://github.com/BrentOzarULTD/SQL-Server-First-Responder-Kit), sp_BlitzBackups, sp_BlitzCache, sp_BlitzFirst, sp_BlitzIndex, sp_BlitzLock, sp_BlitzWho) and Erik Darling's [sp_QuickieStore](https://github.com/erikdarlingdata/DarlingData) into memory and runs them as batches, alongside its own queries from the `Resources` folder.

Because nothing is installed on the instance, **no `EXECUTE` permission on any `sp_*` procedure is needed**.

Running PSBlitz as a member of `sysadmin` gives complete results with no further setup. The rest of this page covers running it without `sysadmin`.

> On SQL Server 2022 and later, `VIEW SERVER STATE` implies the newer, more granular `VIEW SERVER PERFORMANCE STATE`, and `VIEW DATABASE STATE` implies `VIEW DATABASE PERFORMANCE STATE`. Granting the older permissions works on every supported version.

---

## Permissions per check

### Required for everything

| Permission | Why |
|---|---|
| `CONNECT SQL` | Connect to the instance |
| `VIEW SERVER STATE` | DMVs used by every check; also implies `VIEW DATABASE STATE` in every database |
| `VIEW ANY DEFINITION` | Cross-database metadata, database files and owners; also implies `VIEW DEFINITION` in every database |

### Session activity (sp_BlitzWho)

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | |
| `CREATE TABLE` in `tempdb`, plus `ALTER`, `SELECT`, `INSERT`, `UPDATE`, `DELETE` on `SCHEMA::dbo` in `tempdb` | No* | The collection job writes to the permanent tables `tempdb.dbo.BlitzWho_<DirDate>` and `tempdb.dbo.BlitzWhoOutFlag_<DirDate>`, and drops them at the end. These are the only permanent tables PSBlitz creates. |
| `SELECT` on `msdb.dbo.sysjobs` | Yes | Resolves Agent job names. Detected at runtime. |

\* If the login can't create tables in `tempdb` (always the case on Google Cloud SQL), PSBlitz asks for a user database instead. In that database the login needs `CONNECT`, `CREATE TABLE`, `INSERT`, `SELECT`, and the same schema permissions on `SCHEMA::dbo`. On Azure SQL DB the connected database is used.

### Instance info, TempDB usage, open transactions

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | |

### Database info

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | |
| `VIEW ANY DEFINITION` | No | Without it, files and owners of databases the login can't see are missing |
| `CONNECT` on each database | Yes | Needed for per-database details such as log VLF info |

### Backups (sp_BlitzBackups)

| Permission | Optional | Notes |
|---|:---:|---|
| `SELECT` on `msdb.dbo.backupset` and `msdb.dbo.backupmediafamily` | No | The section is empty without it |

### Instance health (sp_Blitz)

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | Returns nothing without it |
| `SELECT` on `msdb.dbo` tables: `sysjobs`, `sysjobsteps`, `sysjobhistory`, `sysjobschedules`, `sysschedules`, `sysjobactivity`, `sysoperators`, `sysalerts`, `sysmaintplan_subplans`, `backupset`, `backupmediafamily`, `restorehistory`, `suspect_pages` | Yes | Agent, backup and corruption checks are skipped without them |
| Database user in each database | Yes | Needed for the user-database object checks |
| `sysadmin` | Yes | Checks that need `xp_regread`, `xp_cmdshell`, `sp_readerrorlog` and similar are skipped without it |

### Objects with dangerous SET options

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW DEFINITION` in each database | No | Reads `sys.sql_modules`. Databases without it are not checked. |

### Security checks

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | |
| `VIEW ANY DEFINITION` | No | Without it every login looks missing and several checks give false results |
| `SELECT` on `msdb.dbo.sysjobs`, `sysjobsteps`, `sysjobschedules`, `sysschedules`, `sysproxies` | Yes | Agent job checks |
| `VIEW ANY CRYPTOGRAPHICALLY SECURED DEFINITION` | Yes | SQL Server 2022+: needed to check SQL login password hashes without `sysadmin`. On SQL Server 2019 and earlier, `CONTROL SERVER` is required instead; it is a highly privileged permission. |
| Database access and `VIEW DEFINITION` in each database | Yes | Needed for complete per-database security checks. A database hidden by metadata visibility cannot be identified in the report. |
| `sysadmin` | Yes | Required to enumerate local Administrators. Other checks depend on their respective permissions. The report starts with a priority 0 "Incomplete Results" finding when run without it, and reports checks skipped for insufficient permissions at priority 50. |

### Waits and "happening now" (sp_BlitzFirst)

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | |
| `SELECT` on `msdb.dbo.backupset` | Yes | Backup-related findings |

### Plan cache (sp_BlitzCache)

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | |
| `VIEW ANY DEFINITION` and a database user (`public` is enough) in each database | Yes | Object name resolution. Without them the Query Type column is not informative, nothing errors. |

### Index diagnostics (sp_BlitzIndex)

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | Errors out without it |
| `VIEW ANY DEFINITION` | No | Returns nothing without it |
| A database user in each target database, or `CONNECT ANY DATABASE`, or on SQL Server 2022+ membership in `##MS_DatabaseConnector##` | No | |

### Deadlocks (sp_BlitzLock)

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW SERVER STATE` | No | Reads the system_health session |
| `SELECT` on `msdb.dbo.sysjobs` and `msdb.dbo.sysjobsteps` | Yes | Without them `client_app` and `object_name` are NULL for deadlocks caused by Agent jobs |

### Statistics and index fragmentation (`-InDepth`)

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW DATABASE STATE` in each database | No | `sys.dm_db_index_physical_stats`, `sys.dm_tran_locks` |
| `SELECT` on **all columns** of each table, including the columns of any filter condition | No | Required by `DBCC SHOW_STATISTICS`. Column-level `SELECT` is not enough. |
| `UNMASK` | Yes | Needed if any column in a statistics object uses Dynamic Data Masking (otherwise `db_ddladmin` membership) |
| No row-level security policy on the table | | `DBCC SHOW_STATISTICS` can't be used on tables with one |

### Query Store (sp_QuickieStore)

| Permission | Optional | Notes |
|---|:---:|---|
| `VIEW DATABASE STATE` in each Query Store database (2022+: `VIEW DATABASE PERFORMANCE STATE`) | No | Reads the `sys.query_store_*` views |
| Rights to run `sp_query_store_flush_db` (`db_owner`) | Yes | Flushes in-memory data to Query Store first. Failure is ignored, the most recent data may be missing. |

---

## GRANT script (SQL Server and Azure SQL Managed Instance)

Covers every check above except what needs `sysadmin`. Run it as a `sysadmin` and replace `PSBlitzLogin` with your login.

```sql
USE [master];
GO
/* Server level */
GRANT VIEW SERVER STATE   TO [PSBlitzLogin];
GRANT VIEW ANY DEFINITION TO [PSBlitzLogin];
/* Connect to all current and future databases (SQL Server 2014+) */
GRANT CONNECT ANY DATABASE TO [PSBlitzLogin];
/*
  Needed for the statistics checks (-InDepth): SELECT on all user tables in every database.
  Skip it if you don't need those checks, or grant SELECT per database instead (see the last section).
*/
GRANT SELECT ALL USER SECURABLES TO [PSBlitzLogin];
GO

/* msdb: Agent and backup history */
USE [msdb];
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'PSBlitzLogin')
  CREATE USER [PSBlitzLogin] FOR LOGIN [PSBlitzLogin];
GRANT SELECT ON dbo.sysjobs               TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysjobsteps           TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysjobhistory         TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysjobschedules       TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysschedules          TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysjobactivity        TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysproxies            TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysoperators          TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysalerts             TO [PSBlitzLogin];
GRANT SELECT ON dbo.sysmaintplan_subplans TO [PSBlitzLogin];
GRANT SELECT ON dbo.backupset             TO [PSBlitzLogin];
GRANT SELECT ON dbo.backupmediafamily     TO [PSBlitzLogin];
GRANT SELECT ON dbo.restorehistory        TO [PSBlitzLogin];
GRANT SELECT ON dbo.suspect_pages         TO [PSBlitzLogin];
GO

/*
  tempdb: session activity tables.
  Granted in model as well because tempdb is re-created from model at every restart.
*/
USE [model];
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'PSBlitzLogin')
  CREATE USER [PSBlitzLogin] FOR LOGIN [PSBlitzLogin];
GRANT CREATE TABLE TO [PSBlitzLogin];
GRANT ALTER, SELECT, INSERT, UPDATE, DELETE ON SCHEMA::dbo TO [PSBlitzLogin];
GO
USE [tempdb];
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'PSBlitzLogin')
  CREATE USER [PSBlitzLogin] FOR LOGIN [PSBlitzLogin];
GRANT CREATE TABLE TO [PSBlitzLogin];
GRANT ALTER, SELECT, INSERT, UPDATE, DELETE ON SCHEMA::dbo TO [PSBlitzLogin];
GO
```

### Per-database alternative

If you'd rather not use `CONNECT ANY DATABASE` and `SELECT ALL USER SECURABLES`, skip those two grants and run this in each database PSBlitz should analyze:

```sql
USE [YourDatabase];
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'PSBlitzLogin')
  CREATE USER [PSBlitzLogin] FOR LOGIN [PSBlitzLogin];
GRANT VIEW DATABASE STATE TO [PSBlitzLogin];
GRANT VIEW DEFINITION     TO [PSBlitzLogin];
GRANT SELECT              TO [PSBlitzLogin];  /* statistics checks */
/* GRANT UNMASK TO [PSBlitzLogin]; */          /* SQL Server 2022+, only if Dynamic Data Masking is used */
GO
```

---

## Azure SQL Database

There is no server-level scope, no `msdb`, no Agent and no `tempdb` access. Everything is granted in the target database, and the session activity tables are created in that database.

```sql
/* Run in the target database as the Microsoft Entra admin or a db_owner */
CREATE USER [user@domain.com] FROM EXTERNAL PROVIDER;
GRANT VIEW DATABASE STATE TO [user@domain.com];
GRANT VIEW DEFINITION     TO [user@domain.com];
GRANT SELECT              TO [user@domain.com];
GRANT CREATE TABLE        TO [user@domain.com];
GRANT ALTER, INSERT, UPDATE, DELETE ON SCHEMA::dbo TO [user@domain.com];
/* GRANT UNMASK TO [user@domain.com]; */  /* only if Dynamic Data Masking is used */
```

Checks that depend on Agent, trace flags, `xp_cmdshell` or `master` are skipped automatically.

## Azure SQL Managed Instance

Behaves like on-premises SQL Server. Use the script above.

## Google Cloud SQL for SQL Server

`sysadmin` and `tempdb` access aren't available. Grant `VIEW SERVER STATE` and `VIEW ANY DEFINITION` at minimum, and give the login `CONNECT`, `CREATE TABLE`, `INSERT`, `SELECT` and the `SCHEMA::dbo` permissions above in one user database for the session activity tables. Checks that depend on unavailable system procedures are skipped automatically.
