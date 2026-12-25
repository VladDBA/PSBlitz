# PSBlitz Security Check Findings

| Priority | Findings Group | Finding |
|----------|---------------|---------|
| 0 | Incomplete Results | Checks executed without sysadmin privileges [5] |
| 1 | Excessive Privileges | sa login is enabled |
| 1 | Excessive Privileges | [Member of local Administrators group](https://vladdba.com/AdministratorsToSysadmin) *(Windows only)* |
| 1 | Excessive Privileges | [SQL Server service account in Administrators group](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 1 | Excessive Privileges | [SQL Server Agent service account in Administrators group](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 1 | Excessive Privileges | [SQL Server Agent service using built-in elevated account](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 1 | Excessive Privileges | [SQL Server service using built-in elevated account](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 1 | Excessive Privileges | [Execute permission on xp_cmdshell](https://vladdba.com/xp-cmdshell) *(Windows only, when a proxy account is configured)* |
| 1 | Excessive Privileges | [sysadmin role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles) |
| 1 | Excessive Privileges | [securityadmin role member](https://vladdba.com/PrivEscPermissions) |
| 1 | Excessive Privileges | [Login with ALTER ANY LOGIN permission](https://vladdba.com/CVE-2026-66823) [8] |
| 1 | Excessive Privileges | Login with ALTER ANY SERVER ROLE or UNSAFE ASSEMBLY permission [8] |
| 1 | Excessive Privileges | db_owner role membership in system database [1] |
| 1 | Excessive Privileges | Powerful database role membership in system database [1] |
| 1 | Excessive Privileges | Nested roles in system database [1] |
| 1 | Failed Login Attempts | Failed login attempts detected [2] |
| 1 | Failed Login Attempts | Failed login attempts targeting sa [2] |
| 1 or 2 | Failed Login Attempts | Repeated failed login attempts [2] |
| 1 | Insufficient Auditing | Failed login auditing not enabled |
| 1 | Linked Server Security | [Linked server with \[sa\] as catch-all](https://vladdba.com/LinkedServers) |
| 1 | Privilege Escalation Path | [Login with CONTROL SERVER permission](https://vladdba.com/PrivEscPermissions) |
| 1 | Privilege Escalation Path | [Login with IMPERSONATE ANY LOGIN permission](https://vladdba.com/PrivEscPermissions) |
| 1 | Privilege Escalation Path | [Login with IMPERSONATE permission on privileged logins](https://vladdba.com/PrivEscPermissions) [13] |
| 1 | Privilege Escalation Path | [High-privilege permission granted to public server role](https://vladdba.com/PrivEscPermissions) |
| 1 | Privilege Escalation Path | [Trustworthy database with privileged owner](https://vladdba.com/TrustworthySysadmin) [6] |
| 1 | Remote Code Execution | [xp_cmdshell enabled - sysadmin privileged OS access](https://vladdba.com/xp-cmdshell) *(Windows only)* [3] |
| 1 | Remote Code Execution | [xp_cmdshell enabled - privileged OS access](https://vladdba.com/xp-cmdshell) *(Windows only)* [3] |
| 1 | Remote Code Execution | [CLR enabled without CLR strict security](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/clr-strict-security) *(SQL Server 2017+ only)* |
| 1 or 2 | Remote Code Execution | SQL Server Agent job executing OS commands *(Windows only)* [4] |
| 1, 2 or 3 | Remote Code Execution | [UNSAFE CLR assembly](https://learn.microsoft.com/en-us/sql/relational-databases/clr-integration/security/clr-integration-code-access-security) [7] |
| 1 | Weak Passwords | Password same as login name |
| 1 | Weak Passwords | Common password |
| 1 | Weak Passwords | Blank password |
| 1 | Weak Passwords | sysadmin login with CHECK_POLICY off |
| 2 | Attack Surface | Database Mail XPs enabled |
| 2 | Attack Surface | [Ad Hoc Distributed Queries enabled](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/ad-hoc-distributed-queries-server-configuration-option?view=sql-server-ver17) |
| 2 | Attack Surface | Agent job runs at startup |
| 2 | Attack Surface | [Remote access enabled](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/configure-the-remote-access-server-configuration-option) |
| 2 | Attack Surface | [Startup stored procedure](https://vladdba.com/StartupProcs) |
| 2 | Attack Surface | [External REST endpoint enabled](https://vladdba.com/sp_invoke_external_rest_endpoint) *(SQL Server 2025+ only)* |
| 2 | Excessive Privileges | [dbcreator role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles) |
| 2 | Excessive Privileges | [serveradmin role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles) |
| 2 | Excessive Privileges | [##MS_DatabaseManager## role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles-introduced-in-sql-server-2022) *(SQL Server 2022+ only)* |
| 2 | Excessive Privileges | [processadmin role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles) |
| 2 | Excessive Privileges | [setupadmin role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles) |
| 2 | Excessive Privileges | [bulkadmin role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles) |
| 2 | Excessive Privileges | [diskadmin role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles) |
| 2 | Excessive Privileges | [##MS_LoginManager## role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles-introduced-in-sql-server-2022) *(SQL Server 2022+ only)* |
| 2 | Excessive Privileges | [##MS_SecurityDefinitionReader## role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles-introduced-in-sql-server-2022) *(SQL Server 2022+ only)* |
| 2 | Excessive Privileges | [##MS_ServerSecurityStateReader## role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles-introduced-in-sql-server-2022) *(SQL Server 2022+ only)* |
| 2 | Excessive Privileges | [SQL Server service account in sysadmin](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 2 | Excessive Privileges | Login with ALTER SETTINGS permission |
| 2 | Excessive Privileges | Login with EXTERNAL ACCESS ASSEMBLY, ALTER ANY CREDENTIAL, ALTER ANY LINKED SERVER, ALTER ANY ENDPOINT, ALTER ANY DATABASE, ALTER ANY SERVER AUDIT, ALTER ANY EVENT SESSION, ADMINISTER BULK OPERATIONS, ALTER TRACE, SHUTDOWN, CONNECT ANY DATABASE or SELECT ALL USER SECURABLES permission [8] |
| 2 | Excessive Privileges | Permission granted to public server role |
| 2 | Excessive Privileges | Permission granted to public database role |
| 2 | Excessive Privileges | [EXECUTE ANY EXTERNAL ENDPOINT permission granted to database user or role](https://vladdba.com/sp_invoke_external_rest_endpoint) *(SQL Server 2025+ only)* |
| 2 | Excessive Privileges | db_owner role membership [1] |
| 2 | Excessive Privileges | Powerful database role membership [1] |
| 2 | Excessive Privileges | guest user enabled |
| 2 | Failed Login Attempts | Failed login attempts detected [2] |
| 2 | Insufficient Auditing | Limited number of error logs retained |
| 2 | Insufficient Auditing | No server audit covering critical security events [9] |
| 2 | Insufficient Hardening | sa login is enabled and renamed |
| 2 | Insufficient Hardening | Database owner is not a valid login [10] |
| 2 or 3 | Pending Configuration Changes | Pending change for the \<option\> option [11] |
| 2 | Linked Server Security | [Linked server with catch-all](https://vladdba.com/LinkedServers) |
| 2 | Linked Server Security | [Linked server using self-mapping](https://vladdba.com/LinkedServers) |
| 2 | Privilege Escalation Path | Cross-database ownership chaining enabled |
| 2 | Privilege Escalation Path | [Database with cross-database ownership chaining enabled](https://learn.microsoft.com/en-us/sql/relational-databases/security/cross-db-ownership-chaining-server-configuration-option) |
| 2 | Privilege Escalation Path | [Trustworthy database with non-privileged owner](https://vladdba.com/TrustworthySysadmin) [6] |
| 2 | Privilege Escalation Path | [Database owned by privileged login](https://vladdba.com/TrustworthySysadmin) [6] |
| 2 | Remote Code Execution | [CLR enabled](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/clr-enabled-server-configuration-option?view=sql-server-ver16) |
| 2 | Remote Code Execution | [OLE Automation Procedures enabled](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/ole-automation-procedures-server-configuration-option?view=sql-server-ver17) |
| 2 | Remote Code Execution | [xp_cmdshell enabled - SQL Server service account](https://vladdba.com/xp-cmdshell) *(Windows only)* [3] |
| 2 | Remote Code Execution | [xp_cmdshell enabled](https://vladdba.com/xp-cmdshell) *(Windows only)* [3] |
| 2 or 3 | Remote Code Execution | [EXTERNAL_ACCESS CLR assembly](https://learn.microsoft.com/en-us/sql/relational-databases/clr-integration/security/clr-integration-code-access-security) [7] |
| 2 | Weak Passwords | Login with CHECK_POLICY off |
| 3 | Attack Surface | [Mixed mode authentication enabled](https://learn.microsoft.com/en-us/sql/relational-databases/security/choose-an-authentication-mode) |
| 3 | Excessive Privileges | Nested roles [1] |
| 3 | Insufficient Auditing | [Server audit does not cover all critical security events](https://andreas-wolter.com/en/202507_recommended_security_auditing_databases_sql_server/) [9] |
| 3 | Insufficient Hardening | Orphaned database user *(SQL Server 2012+ only)* [12] |
| 3 | Linked Server Security | [Linked server without a security context](https://vladdba.com/LinkedServers) |
| 3 | Linked Server Security | [Linked server with explicit mapping to remote login](https://vladdba.com/LinkedServers) |
| 3 | Linked Server Security | [Linked server using impersonation](https://vladdba.com/LinkedServers) |
| 3 | Remote Code Execution | [xp_cmdshell enabled - proxy account](https://vladdba.com/xp-cmdshell) *(Windows only)* [3] |
| 50 | Check Failed | [Could not enumerate local Administrators group members](https://vladdba.com/AdministratorsToSysadmin) *(Windows only)* |
| 50 | Check Failed | Could not read login auditing configuration |
| 50 | Check Failed | *\<check name\>* - failed (database level checks also list the affected database) |
| 50 | *Original findings group* | *\<check name\>* - skipped (database level checks also list the affected database when visible) |

## Check IDs

Every check has an internal Check ID that is used for documentation and troubleshooting purposes only, it is not part of the HTML or Excel output.
A check keeps its Check ID for all the rows it produces, including priority 50 rows for checks skipped due to missing permissions or failed for another reason.
IDs are never reused or renumbered, and are grouped by area:

| Range | Area |
|-------|------|
| 1xx | Instance configuration |
| 2xx | Logins, permissions and passwords |
| 3xx | Failed logins and other entries in the instance log |
| 4xx | Database level configurations |
| 5xx | Service accounts, host OS and SQL Server Agent |
| 9xx | Meta (information about the security check run itself) |

| Check ID | Check |
|----------|-------|
| 101 | xp_cmdshell enabled (all variants, see [3]) |
| 102 | Mixed mode authentication enabled |
| 103 | Linked server with \[sa\] as catch-all |
| 104 | Linked server with catch-all |
| 105 | Linked server using self-mapping |
| 106 | Linked server without a security context |
| 107 | Linked server with explicit mapping to remote login |
| 108 | Linked server using impersonation |
| 109 | Database Mail XPs enabled |
| 110 | CLR enabled |
| 111 | CLR enabled without CLR strict security |
| 112 | OLE Automation Procedures enabled |
| 113 | Ad Hoc Distributed Queries enabled |
| 114 | Cross-database ownership chaining enabled |
| 115 | Startup stored procedure |
| 116 | Remote access enabled |
| 117 | External REST endpoint enabled |
| 118 | Pending change for a security relevant configuration option (see [11]) |
| 201 | sa login is enabled (including renamed) |
| 202 | Fixed server role members (sysadmin, securityadmin, dbcreator, serveradmin, processadmin, setupadmin, bulkadmin, diskadmin, ##MS_DatabaseManager##, ##MS_LoginManager##, ##MS_SecurityDefinitionReader##, ##MS_ServerSecurityStateReader##) |
| 203 | Login with CONTROL SERVER permission |
| 204 | Login with IMPERSONATE ANY LOGIN permission |
| 205 | Login with IMPERSONATE permission on privileged logins (see [13]) |
| 206 | Login with ALTER SETTINGS permission |
| 207 | Permission granted to public server role |
| 208 | High-privilege permission granted to public server role |
| 209 | Execute permission on xp_cmdshell |
| 210 | Weak passwords (same as login name, common password, blank password) |
| 211 | Login with CHECK_POLICY off |
| 212 | Other powerful server level permissions granted directly to logins and server roles (see [8]) |
| 301 | Failed login auditing not enabled |
| 302 | Failed login attempts (summary, targeting sa and repeated attempts, see [2]) |
| 303 | Limited number of error logs retained |
| 304 | Server audit coverage of critical security events (see [9]) |
| 401 | db_owner role membership |
| 402 | Powerful database role membership |
| 403 | Nested roles |
| 404 | guest user enabled |
| 405 | UNSAFE and EXTERNAL_ACCESS CLR assemblies |
| 406 | Permission granted to public database role |
| 407 | EXECUTE ANY EXTERNAL ENDPOINT permission granted to database user or role |
| 408 | Database with cross-database ownership chaining enabled |
| 409 | Trustworthy databases and databases owned by privileged logins |
| 410 | Orphaned database users (see [12]) |
| 411 | Database owner is not a valid login (see [10]) |
| 501 | Local Administrators group members |
| 502 | SQL Server and SQL Server Agent service accounts in Administrators group |
| 503 | SQL Server Agent service using built-in elevated account |
| 504 | SQL Server service using built-in elevated account |
| 505 | SQL Server service account in sysadmin |
| 506 | SQL Server Agent job executing OS commands |
| 507 | Agent job runs at startup |
| 900 | Checks executed without sysadmin privileges |

---

**[1] - Priority escalates to 1 in system databases**
`db_owner role membership`, `Powerful database role membership`, and `Nested roles` are normally Priority 2, 2, and 3 respectively. If the finding is in `master` or `msdb`, all three are bumped to Priority 1 and ` in system database` is appended to the finding name.

**[2] - Failed login attempt findings**
`Failed login attempts detected` summarizes the current and previous error log: Priority 1 if 10 or more failed login attempts are found; Priority 2 if fewer than 10.
Attempts are additionally grouped by login name and client address (top 20 groups): any group targeting `sa` is reported as `Failed login attempts targeting sa` (Priority 1); other groups with 10 or more attempts are reported as `Repeated failed login attempts` (Priority 1 if 100 or more attempts, otherwise Priority 2).
On Azure SQL Managed Instance, failed attempts for `AzureSQLConnectivityChecker` are excluded from both the summary and grouped findings.

**[3] - xp_cmdshell findings are mutually exclusive**
Only one of the five xp_cmdshell findings fires per run depending on the service account and proxy account configuration: (a) Priority 1 - service account is admin/LocalSystem *and* a non-admin proxy exists; (b) Priority 1 - service account is admin/LocalSystem with no proxy, *or* the proxy account is an admin; (c) Priority 2 - local Administrators group membership could not be determined (e.g. the caller is not a sysadmin); (d) Priority 2 - no proxy and service account is not admin/LocalSystem; (e) Priority 3 - non-admin proxy exists and service account is not admin/LocalSystem.

**[4] - Agent job OS command findings escalate with the service account**
Priority 1 if the step runs as the SQL Agent service account (no proxy) and that account is LocalSystem/NT AUTHORITY\SYSTEM or a member of the local Administrators group; Priority 2 otherwise. T-SQL job steps that call `xp_cmdshell` or `sp_OACreate` are also reported, always at Priority 2.

**[5] - Running without sysadmin**
This priority 0 finding appears first when the login is not a sysadmin. Checks skipped due to missing permissions have priority 50 and retain their original Check ID and findings group; other errors are reported as `Check Failed`. Some results may still be incomplete because of metadata visibility. Databases hidden from the login cannot be listed.

**[6] - Privileged owner**
A database owner is considered privileged if it is `sa`, a member of `sysadmin` or `securityadmin`, or holds `CONTROL SERVER` or `IMPERSONATE ANY LOGIN`. Databases whose owner SID no longer maps to a login are reported under the TRUSTWORTHY findings when TRUSTWORTHY is on.

**[7] - CLR assembly priority**
`UNSAFE` assemblies are Priority 1 and `EXTERNAL_ACCESS` assemblies Priority 2 while CLR integration is enabled. If `clr enabled` is off, both are reported at Priority 3 since they cannot execute until someone enables it.

**[8] - Other powerful server level permissions**
Reported for enabled logins and server roles that have the permission granted directly (disabled logins, `sa`, `sysadmin`, `public`, `NT SERVICE\*` accounts and `##...##` principals are skipped). `ALTER ANY LOGIN`, `ALTER ANY SERVER ROLE` and `UNSAFE ASSEMBLY` are Priority 1, all the others Priority 2. The permission name is part of the finding, e.g. `Login with ALTER TRACE permission`. Each permission a principal holds is reported as its own finding.
The `ALTER ANY LOGIN` finding links to the write-up of CVE-2026-66823: on instances without the December 2026 security patch, the holder of this permission can reset the password of a lower-privileged login that has `IMPERSONATE` on a privileged login (reported by `Login with IMPERSONATE permission on privileged logins`) and use it to escalate to sysadmin-equivalent access. SQL Server already blocks `ALTER ANY LOGIN` holders from altering logins that are sysadmin or securityadmin members or have `CONTROL SERVER` or `IMPERSONATE ANY LOGIN`, but not logins that can impersonate them.

**[9] - Server audit coverage**
The check looks at 23 audit action groups covering failed and successful logins, changes to logins, roles, permissions, principals and ownership (server and database level), impersonation, DBCC, server state and operations, and changes to the audit itself. A group counts as covered only if it is part of an enabled server audit specification, belonging to an enabled audit that is running, with no filter predicate on the audit (SQL Server 2012+). Priority 2 if none of the groups are covered, Priority 3 if some are. The finding lists the groups that are missing and the ones that are only covered by a filtered audit.
If the caller can't read the runtime state of the audits, enabled audits are assumed to be running, and if the audits themselves are not visible (no sysadmin, `VIEW ANY DEFINITION` or `ALTER ANY SERVER AUDIT`) the check is reported as `Check Failed`.

**[10] - Database owner is not a valid login**
The owner SID of the database doesn't match any login on the instance. TRUSTWORTHY databases with such an owner are reported by the TRUSTWORTHY findings instead. Requires sysadmin or `VIEW ANY DEFINITION` so that all logins are visible, otherwise the check is reported as `Check Failed`.

**[11] - Pending configuration changes**
Reported when `value` and `value_in_use` differ in `sys.configurations` for the options checked elsewhere in this script (`xp_cmdshell`, `Ole Automation Procedures`, `clr enabled`, `clr strict security`, `Ad Hoc Distributed Queries`, `Database Mail XPs`, `remote access`, `cross db ownership chaining` and `external rest endpoint enabled`). Priority 2 if the pending change increases the attack surface (or turns off `clr strict security`), Priority 3 if it reduces it, since the instance keeps running with the risky setting until the change is applied.

**[12] - Orphaned database users**
SQL, Windows user and Windows group database users that use instance level authentication and are mapped to a SID that doesn't exist as a login. Users without a login, contained database users, `dbo`, `guest` and system users are excluded. Only checked in user databases that are safe to query for permissions, on SQL Server 2012+, and requires sysadmin or `VIEW ANY DEFINITION` so that all logins are visible, otherwise the check is reported as `Check Failed`.

**[13] - IMPERSONATE on privileged logins**
Reported when a login or server role has `IMPERSONATE` (or `CONTROL`) on a login that is `sa`, a member of `sysadmin` or `securityadmin`, or holds `CONTROL SERVER` or `IMPERSONATE ANY LOGIN`. On instances without the December 2026 security patch (CVE-2026-66823), the finding also serves as the second half of an escalation chain: anyone with `ALTER ANY LOGIN` (see [8]) can reset the password of the impersonating login and then impersonate the privileged one.