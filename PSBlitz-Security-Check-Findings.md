# PSBlitz Security Check Findings

| Priority | Findings Group | Finding |
|----------|---------------|---------|
| 1 | Incomplete Results | Checks executed without sysadmin privileges [5] |
| 1 | Excessive Privileges | sa login is enabled |
| 1 | Excessive Privileges | [Member of local Administrators group](https://vladdba.com/AdministratorsToSysadmin) *(Windows only)* |
| 1 | Excessive Privileges | [SQL Server service account in Administrators group](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 1 | Excessive Privileges | [SQL Server Agent service account in Administrators group](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 1 | Excessive Privileges | [SQL Server Agent service using built-in elevated account](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 1 | Excessive Privileges | [SQL Server service using built-in elevated account](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 1 | Excessive Privileges | [Execute permission on xp_cmdshell](https://vladdba.com/xp-cmdshell) *(Windows only, when a proxy account is configured)* |
| 1 | Excessive Privileges | [sysadmin role member](https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles) |
| 1 | Excessive Privileges | [securityadmin role member](https://vladdba.com/PrivEscPermissions) |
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
| 1 | Privilege Escalation Path | [Login with IMPERSONATE permission on privileged logins](https://vladdba.com/PrivEscPermissions) |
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
| 2 | Excessive Privileges | [SQL Server service account in sysadmin](https://vladdba.com/SQLServerSvcAccount) *(Windows only)* |
| 2 | Excessive Privileges | Login with ALTER SETTINGS permission |
| 2 | Excessive Privileges | Permission granted to public server role |
| 2 | Excessive Privileges | Permission granted to public database role |
| 2 | Excessive Privileges | [EXECUTE ANY EXTERNAL ENDPOINT permission granted to database user or role](https://vladdba.com/sp_invoke_external_rest_endpoint) *(SQL Server 2025+ only)* |
| 2 | Excessive Privileges | db_owner role membership [1] |
| 2 | Excessive Privileges | Powerful database role membership [1] |
| 2 | Excessive Privileges | guest user enabled |
| 2 | Failed Login Attempts | Failed login attempts detected [2] |
| 2 | Insufficient Auditing | Limited number of error logs retained |
| 2 | Insufficient Hardening | sa login is enabled and renamed |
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
| 3 | Linked Server Security | [Linked server without a security context](https://vladdba.com/LinkedServers) |
| 3 | Linked Server Security | [Linked server with explicit mapping to remote login](https://vladdba.com/LinkedServers) |
| 3 | Linked Server Security | [Linked server using impersonation](https://vladdba.com/LinkedServers) |
| 3 | Remote Code Execution | [xp_cmdshell enabled - proxy account](https://vladdba.com/xp-cmdshell) *(Windows only)* [3] |
| 3 | Check Failed | [Could not enumerate local Administrators group members](https://vladdba.com/AdministratorsToSysadmin) *(Windows only)* |
| 3 | Check Failed | Could not read login auditing configuration |
| 50 | Check Failed | Check failed for [database] |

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
The checks are designed to be run by a sysadmin. When they are not, this finding is added and the checks that require elevated permissions (local Administrators group, service accounts, weak passwords, error log and registry reads, Agent jobs, inaccessible databases) are skipped or reported as `Check Failed` instead of aborting the whole run.

**[6] - Privileged owner**
A database owner is considered privileged if it is `sa`, a member of `sysadmin` or `securityadmin`, or holds `CONTROL SERVER` or `IMPERSONATE ANY LOGIN`. Databases whose owner SID no longer maps to a login are reported under the TRUSTWORTHY findings when TRUSTWORTHY is on.

**[7] - CLR assembly priority**
`UNSAFE` assemblies are Priority 1 and `EXTERNAL_ACCESS` assemblies Priority 2 while CLR integration is enabled. If `clr enabled` is off, both are reported at Priority 3 since they cannot execute until someone enables it.