# PSBlitz

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue.svg)](https://github.com/PowerShell/PowerShell)
[![Windows PowerShell](https://img.shields.io/badge/Windows-PowerShell%207.x-5E5E5E.svg)](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-windows)
[![Linux](https://img.shields.io/badge/Linux-PowerShell%207.x-orange.svg)](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-linux)
[![SQL Server](https://img.shields.io/badge/SQL%20Server-2014%2B-0078D4.svg)](https://learn.microsoft.com/en-us/sql/sql-server)
[![Azure SQL DB](https://img.shields.io/badge/Azure%20SQL-Database-0078D4.svg)](https://learn.microsoft.com/en-us/azure/azure-sql/database/sql-database-paas-overview)
[![Azure SQL MI](https://img.shields.io/badge/Azure%20SQL-Managed%20Instance-0078D4.svg)](https://learn.microsoft.com/en-us/azure/azure-sql/managed-instance/sql-managed-instance-paas-overview)
[![Google Cloud SQL](https://img.shields.io/badge/Google%20Cloud-SQL-4285F4.svg)](https://cloud.google.com/sql)
[![Code Signing](https://img.shields.io/badge/Code%20Signing-Verified-brightgreen.svg)](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-windows)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

> A PowerShell-based SQL Server performance diagnostics and health check tool.

<a name="header1"></a>

## Navigation

- [Intro](#intro)
- [Notable Changes](#notable-changes)
- [Features overview](#features-overview)
- [Compatibility](#compatibility)
- [Prerequisites](#prerequisites)
- [Installation](#installation)
- [What it does](#what-it-does)
- [Default check VS in-depth check](#default-check-vs-in-depth-check)
- [Output files](#output-files)
- [Usage examples](#usage-examples)
- [Acknowledgments](#acknowledgments)
- [Contributing](#contributing)
- [Support](#support)
- [Screenshots](#screenshots)
- [License](/LICENSE)

## Intro

Since I'm a big fan of [Brent Ozar's](https://www.brentozar.com/) [SQL Server First Responder Kit](https://github.com/BrentOzarULTD/SQL-Server-First-Responder-Kit) and I've found myself in many situations where I would have liked a quick way to easily export the output of sp_Blitz, sp_BlitzCache, sp_BlitzFirst, sp_BlitzIndex, sp_BlitzLock, and sp_BlitzWho to Excel, as well as saving to disk the execution plans identified by sp_BlitzCache and deadlock graphs from sp_BlitzLock, I've decided to put together a PowerShell script that does just that.\

### Notable changes

As of version __3.0.0__, PSBlitz is also capable of exporting the report to HTML making Excel/Office no longer a hard requirement for running PSBlitz.\
As of version __4.0.1__, PSBlitz is also compatible with Azure SQL DB and Azure SQL Managed Instance. \
As of version __4.3.4__, PSBlitz can be executed using PowerShell on Linux, the output will default to HTML regardless of the option used.\
As of version __5.3.0__, PSBlitz replaces the non-stred-procedure version of sp_BlitzQuery store with a modified, non-stored-procedure, version of sp_QuickieStore.\
As of version __6.2.0__, PSBlitz supports Microsoft Entra ID (Azure AD) authentication, including MFA, via the `-AADAuth` switch.

## Features overview

- SQL Server health checks
- Performance diagnostics
- Query analysis
- Deadlock investigation
- Azure SQL DB support
- Cross-platform compatibility
- Microsoft Entra ID (Azure AD) authentication with MFA support
- Quick snapshot of what's happening now via `-Now`

## Compatibility

PSBlitz can be executed with:

- Windows PowerShell  5.1
- PowerShell 7.x
- PowerShell 7.x on Linux

## Prerequisites

1. In order to be able to run the PSBlitz.ps1 script, you'll need to unblock it:

    ```PowerShell
    Unblock-File .\PSBlitz.ps1
    ```

2. If you want the report to be in Excel format, then you'll need eithr the MS Office suite or the [ImportExcel PowerShell module](https://www.powershellgallery.com/packages/ImportExcel) installed on the machine where you're running PSBlitz from, otherwise use the HTML format.
3. Sufficient permissions to query DMVs, server state, and get database objects' definitions. See [PERMISSIONS.md](PERMISSIONS.md) for the minimum permissions required to run PSBlitz without `sysadmin`.
4. If you want to authenticate with Microsoft Entra MFA (`-AADAuth`), you'll need the [Az PowerShell module](https://www.powershellgallery.com/packages/Az) installed:

    ```PowerShell
    Install-Module Az -Scope CurrentUser
    ```

You __don't need__ to have any of the sp_Blitz stored procedures present on the instance that you're executing PSBlitz.ps1 for, all the scripts are contained in the `PSBlitz\Resources` directory in non-stored procedure format.

## Installation

Download the latest zip file from the [Releases](https://github.com/VladDBA/PSBlitz/releases) section of the repository and extract its contents.

As of version 5.1.0, PSBlitz.ps1 from the PSBlitz.zip archive found in every release is signed with a code-signing certificate.

For versions pre 5.1.0, if your PowerShell execution policy is RemoteSigned, you would need to run the following command (update the path to match yours):

```PowerShell
Unblock-File C:\PathToFolder\PSBlitz\PSBlitz.ps1
```

__Do not change the directory structure and/or file names.__

[*Back to top*](#header1)

## What it does

PSBlitz.ps1 uses slightly modified, non-stored-procedure versions, of the following components
from [Brent Ozar's](https://www.brentozar.com/) [SQL Server First Responder Kit](https://github.com/BrentOzarULTD/SQL-Server-First-Responder-Kit), as well as [Erik Darling's](https://erikdarlingdata.com/) [sp_QuickieStore](https://github.com/erikdarlingdata/DarlingData/tree/main/sp_QuickieStore).\
You can find the all the scripts in the repository's [Resources](/Resources) directory.\
\
*Note that I'm using the original stored procedure names puerly for example purposes, PSBlitz does not create or require the sp_Blitz stored procedures to exist on the instance.*

### Outputs the following to an Excel spreadsheet or to an HTML report

- Instance information
- Currently opened transactions (if any)
- Wait stats - from sp_BlitzFirst
- Currently running queries - from sp_BlitzWho
- Instance health-related findings - from sp_Blitz
- [Instance security-related findings](PSBlitz-Security-Check-Findings.md)
- tempdb size and usage information per object and session
- Index-related issues and recommendations - from sp_BlitzIndex
- Top 10 most resource intensive queries - from sp_BlitzCache
- Deadlock related information from the past 15 days - from sp_BlitzLock
- Information about Azure SQL DB resources, resource usage, database and database configuration
- Information about all databases and their files or for a single database in case of a database-specific check
- Query Store information in the case of a database-specific check on an eligible database - from sp_QuickieStore
- Statistics details for a given database - in the case of database-specific check or if a database accounts for at least 2/3 of the sp_BlitzCache data
- Index Fragmentation information for a given database - in the case of database-specific check or if a database accounts for at least 2/3 of the sp_BlitzCache data

Exports the following files:

- Execution plans (as .sqlplan files) - from the same dataset generated by sp_BlitzCache
- Execution plans (as .sqlplan files) - from the sample execution plans provided by `sp_BlitzIndex @Mode = 0` and `sp_BlitzIndex @Mode = 4` for missing index suggestions (only on SQL Server 2019)
- Execution plans (as .sqlplan files) of currently running sessions - from the same dataset generated by sp_BlitzWho
- Deadlock graphs (as .xdl files) - from the same dataset generated by sp_BlitzLock
- Execution plans (as .sqlplan files) - from sp_BlitzLock if any of the execution plans involved in deadlocks are still in the plan cache at the time of the check
- Execution plans (as .sqlplan files) - from sp_QuickieStore in the case of a database-specific check on an eligible database

### Note

- If the execution of PSBlitz took longer than 15 minutes up until the call to sp_BlitzLock, the timeframe for sp_BlitzLock will be narrowed down to the last 7 days in order to keep execution time within a reasonable amount.
- If PSBlitz detects an exclusive lock being held on a table or index it will automatically skip that table/index from the index fragmentation information and will make a note of that in the Execution Log.
- If the instance has 50 or more user databases, PSBlitz will automatically limit the following checks to the database that appears the most in the data returned by the cache related checks:
  - Index Summary
  - Index Usage Details
  - (Detailed) Index Diagnosis

  The behavior can be controlled via the `-MaxUsrDBs` parameter, but only change the value if most of those databases don't have too many tables, or you've opted to output to HTML and have enough RAM for PS to handle the data (PSBlitz will limit the output to 10k records if more rows are returned)

- HTML Index Diagnosis and Extended Index Diagnosis pages can be filtered by database name, or by finding when the index info covers a single database (database-specific checks, Azure SQL DB, or instances that reach the `-MaxUsrDBs` limit).

- HTML Index Usage, Index Diagnosis, and Extended Index Diagnosis pages with more than 250 rows have navigation controls and display 250 rows at a time. Their existing filters and Index Usage sorting apply to all returned rows, including those on other pages. JavaScript is required to browse beyond the first page; existing query result limits still apply.

- If the database targeted by the "stats info" and "index fragmentation info" steps have lots of tables/indexes/partitions/statistics, the following limits will be applied:
  - Stats Info - Limited to 10k records ordered by modified percent descending.
  - Index Fragmentation Info - Limited to 20k records ordered by avg fragmentation percent descending, size descending.

## Limitations

### Check targets

- For the time being PSBlitz.ps1 can only run against SQL Server instances, Azure SQL DB, and Azure SQL Managed Instance, but not against Amazon RDS.
- Microsoft Entra ID authentication (`-AADAuth`) requires the Az PowerShell module and a version of Az.Accounts that supports `Connect-AzAccount -AuthScope`.

### Excel

- If you're using a 32bit installation of Excel and opt for the xlsx output, you might run into "out of memory" errors.\
That's not an issue with PSBlitz, it's the direct result of opting to still use 32bit software in `SELECT DATEPART(YEAR,GETDATE()) AS current_year`.

## Known issues

When running PSBlitz with the Excel output, if you (open and) close an Excel window in parallel with PSBlitz's execution you'll also cause the Excel session used by PSBlitz to close, leading to the following error message:\
`You cannot call a method on a null-valued expression.`\
__Solution:__
Don't do that :)

When running PSBlitz with the Excel output, if the Excel report template was saved with focus on one of the pages that actually has data written to it during PSBlitz's execution, then there is a very noticeable performance degradation for all steps that involve writing to Excel.\
__Solution:__
Open PSBlitzOutput.xlsx (found in PSBlitz's Resources folder) click on the first Intro sheet, select cell A1, save and close the file.

[*Back to top*](#header1)

## Paramaters

| Parameter | Description|
|-----------|------------|
|`-ServerName`|The name of your SQL Server instance or Azure SQL DB connection info. <br><br> Accepted input format: <br> `HostName\InstanceID` for named instances. <br> `HostName,Port` when using a port number instead of an instance ID. <br> `HostName` for default instances. <br><br>For Azure SQL DB the format is: <br> `YourServer.database.windows.net,PortNumber:YourDatabase` if you want to specify the port number. <br> `YourServer.database.windows.net:YourDatabase` if you don't want to specify the port number. <br> If your Azure SQL DB instance doesn't use the `database.windows.net` portion (e.g.: it's configured to use an IP instead) then you should provide the database name via the `-CheckDB` parameter.<br><br>Other options:<br> If you provide `?` or `Help` as a value for `-ServerName`, the script will return a brief help menu. <br> If no value is provided, the script will go into interactive mode and prompt for the appropriate input|
|`-SQLLogin`|The name of the SQL login used to run the script. If not provided, the script will use integrated security.|
|`-SQLPass`|The password for the SQL login provided via the `-SQLLogin` parameter. <br>If `-SQLLogin` is provided without `-SQLPass`, you'll be prompted for the password securely. <br>The password is passed to SQL Server via a `SqlCredential` and is never embedded in the connection string.<br>Use single quotes if the password contains `$` or backticks. Avoid passing passwords on the command line when possible, as they may end up in the shell history or process arguments.|
|`-Encrypt`|Switch used to encrypt the connection to SQL Server using TLS when using SQL login or integrated security. The server must present a certificate trusted by the client machine, unless `-TrustServerCertificate` is used. <br>Connections made with `-AADAuth` are always encrypted.|
|`-TrustServerCertificate`|Switch used to skip validation of the server's TLS certificate, for example when it's self-signed. <br>The connection can then be intercepted by someone impersonating the server, so only use it with servers and networks you trust. Off by default.|
|`-AADAuth`|Switch used to authenticate with Microsoft Entra ID (Azure AD) instead of SQL login or integrated security. Supports MFA. Requires the Az PowerShell module.<br>If `-SQLLogin` is also provided, `-AADAuth` takes precedence.|
|`-AADLogin`|The UPN of the Entra ID account to use (e.g.: `user@domain.com`). <br>If omitted, the current Az module context is used, or you'll be prompted to sign in. Only used with `-AADAuth`.|
|`-TenantId`|The Entra ID tenant ID (GUID) or domain (e.g.: `contoso.com`) to authenticate against.<br> Use it when the account has access to multiple tenants or the default context is the wrong one.<br> If not provided, you'll be prompted to select a tenant from a list of available tenants.<br> Only used with `-AADAuth`.|
|`-InDepth`|Switch which tells PSBlitz.ps1 to run a more in-depth check against the instance/database. Omit for default check.|
|`-Now`|Switch used to get a quick snapshot of what's happening now, without having to wait for index and the bulk of cache-related info to be returned. <br>Similar to a default check, but skips instance health, waits since startup, Query Store, anything index-related, backup, and security checks, and limits the plan cache analysis to the past 30 minutes. <br>Statistics info is only retrieved if `-CheckDB` is specified. <br>`-InDepth` and `-CacheMinutesBack` are ignored when `-Now` is used. <br>Only available from the command line and the GUI, not from interactive mode. See [The snapshot check](#the-snapshot-check--now).|
|`-CheckDB`|Used to provide the name of a specific database against which sp_BlitzIndex, sp_BlitzCache, and sp_BlitzLock will be ran. Omit to run against the whole instance.<br><br>__For Azure SQL DB__<br>Can also be used to provide the name of the Azure SQL DB database if you haven't provided it as part of the <br>`-ServerName` paramter.<br>If the database name is not provided here, nor as part of the `-ServerName`, and the environment is detected as Azure SQL DB, then you'll be prompted to provide the database name.|
|`-CacheTop`| Used to specify if more/less than the default top 10 queries should be returned for the sp_BlitzCache step. Only works for HTML output (`-ToHTM Y`). Has no effect on the `recent compilations` sort order. <br>Setting this parameter to 0 will skip the plan cache analysis step altogether.<br>Defaults to 10.|
|`-QueryStoreTop`|Used to specify if more/less than the default top 20 queries should be returned for the Query Store step. <br>Setting this parameter to 0 will skip the Query Store analysis step altogether.<br>Defaults to 20.|
|`-CacheMinutesBack`|Used to specify how many minutes back to begin plan cache analysis. <br>Defaults to entire contents of the plan cache since instance startup.<br> In order to avoid missing the desired timeframe, the value is dynamically adjusted based on the runtime of PSBlitz up until the plan cache analysis point.|
|`-QueryStoreIntervalStart`|The start date and time (format __yyyy-mm-dd HH:mm__) for the Query Store interval. If provided, the script will validate the format and use it as the lower bound for the queries retrieved from the Query Store.|
|`-QueryStoreIntervalEnd`|The end date and time (format __yyyy-mm-dd HH:mm__) for the Query Store interval. If `-QueryStoreIntervalStart` is provided and `-QueryStoreIntervalEnd` is not provided, it defaults to the current date and time. <br>If provided, the script will validate the format and use it as the upper bound for the queries retrieved from the Query Store.|
|`-OutputDir`|Used to provide a path where the output directory should be saved to. <br>Defaults to PSBlitz.ps1's directory if not specified or a non-existent path is provided.|
|`-ToHTML`|Switch used to output the report as HTML instead of an Excel file. This is perfect when running PSBlitz from a machine that doesn't have Office installed.|
|`-ForceExcelApp`|Switched used to force PSBlitz to write the report using the Excel app even if the ImportExcel PS module is installed.|
|`-GUI`|Switch used to open a GUI form to provide input parameters instead of running it from the command line.|
|`-ZipOutput`| Switch which will tell PSBlitz.ps1 to also create a zip archive of the output files.|
|`-OpenReport`|Switch used to open the report once PSBlitz is done: the index page in the default browser for HTML output, otherwise the Excel file. Off by default.|
|`-BlitzWhoDelay`|Used to sepcify the number of seconds between each active session data capture. <br>Defaults to 10 if not specified, meaning that active session data will be captured every 10 seconds.|
|`-ConnTimeout`|Can be used to increased the timeout limit in seconds for connecting to SQL Server. <br>Defaults to 45 seconds if not specified.|
|`-MaxTimeout`|Can be used to set a higher timeout for sp_BlitzIndex and Stats and Index info retrieval. <br>Defaults to 1000 (16.6 minutes).|
|`-RetryOnTimeout`|Used to include timeout errors in the list of transient errors for which the retry logic kicks in.|
|`-MaxUsrDBs`|Can be used to tell PSBlitz to raise the limit of user databases based on which index-related info is limited to only the "loudest" database in the cache results. <br>Defaults to 50. <br>Only change it if you're using using HTML output and have enough RAM to handle the increased data that PS will have to process.|
|`-SkipChecks`|Used to specify one or more (comma-separated) checks to skip.<br> Currently supports <br> `IndexFrag` - skip the index fragmentation check. <br> `StatsInfo` - skip the statistics information check. <br> `Deadlock` - skip the deadlock information cehck. <br> `PlanCache` - skips plan cache check. <br> `QueryStore` - skip query store check. <br> `Security` - skip security check.|
|`-DebugInfo`|Switch used to get more information for debugging and troubleshooting purposes.|

[*Back to top*](#header1)

## Microsoft Entra ID authentication

When `-AADAuth` is used, PSBlitz gets an access token for `https://database.windows.net/` through the Az module and uses it for all connections to the target.

- If a matching Az context (account and tenant) already exists, PSBlitz tries to reuse it silently.
- If there's no matching context, or the cached context can't get a token for Azure SQL (for example because of MFA or conditional access), PSBlitz runs `Connect-AzAccount -AuthScope https://database.windows.net/` and you'll be prompted to sign in.
- If `-TenantId` is not provided, PSBlitz stays in the tenant of the cached context, otherwise it uses the account's home tenant.
- In interactive mode, PSBlitz asks whether to use Entra ID authentication, and if so, prompts for the account UPN and tenant (both optional).

__Note:__ the access token is requested once, when PSBlitz starts, and is reused for the whole run, including the session activity collection. Entra ID access tokens are short-lived, so a very long run (for example an in-depth check on a large instance) might fail with login errors once the token expires.

[*Back to top*](#header1)

## Default check VS in-depth check

### The default check returns the following data

- Instance resource and configuration overview
- Open transactions
- Tempdb configuration and usage
- Database(s) configuration and size overview
  - also outputs database scoped configuration in case of a database-specific check
- Instance health information (skipped on Azure SQL DB)
- What's going on during a 30 second interval in terms of waits and resource usage
- Top 10 (the number can be modified via the `-CacheTop` parameter) queries found in the plan cache by CPU and duration
- Index diagnostics for all databases
- Deadlock information for the past 15 days (automatically reduced to 7 days if PSBlitz ran for over 15 minutes already)
- Session activity collected during the execution of PSBlitz, polled every 10 seconds (the number of seconds can be controlled via the `-BlitzWhoDelay` parameter)

### The in-depth check returns the following data

- Instance resource and configuration overview
- Open transactions
- Tempdb configuration and usage
- Database(s) configuration and size overview
  - also outputs database scoped configuration in case of a database-specific check
- Instance health and database objects information (skipped on Azure SQL DB)
- Database objects created with dangerous SET options (if databases with such objects are identified in the instance health step)
- What's going on during a 30 second interval in terms of waits and resource usage
- Waits stats info since last instance restart
- Storage stats since last instance restart
- Perfmon stats since last instance restart
- Top 10 (the number can be modified via the `-CacheTop` parameter) queries found in the plan cache by:
  - CPU
  - Duration
  - Reads
  - Writes
  - Executions
  - Memory Grant
  - Spills to tempdb
  - Duplicate Plans
- Top 50 queries by recent plan compilations
- Database index summary
- Index usage information
- Detailed index diagnostics
- Deadlock information for the past 15 days (automatically reduced to 7 days if PSBlitz ran for over 15 minutes already)
- Session activity collected during the execution of PSBlitz, polled every 10 seconds (the number of seconds can be controlled via the `-BlitzWhoDelay` parameter)

### The snapshot check (`-Now`)

Using `-Now` returns a quick snapshot of what's happening on the instance without waiting for the index and plan cache heavy parts of a default check:

- Instance resource and configuration overview
- Open transactions
- Tempdb configuration and usage
- Database(s) configuration and size overview
  - also outputs database scoped configuration in case of a database-specific check
- What's going on during a 30 second interval in terms of waits and resource usage
- Top 10 (the number can be modified via the `-CacheTop` parameter) queries found in the plan cache by CPU and duration, but only for the past 30 minutes
- Deadlock information for the past 2 hours (can be skipped via `-SkipChecks Deadlock`)
- Session activity collected during the execution of PSBlitz, polled every 10 seconds (the number of seconds can be controlled via the `-BlitzWhoDelay` parameter)
- Statistics information, only if `-CheckDB` is specified

The following are automatically skipped:

- Instance health
- Waits, storage, and perfmon stats since startup
- Query Store
- Anything index-related
- Backup check
- Security check

### Database-specific checks

Using `-CheckDB SomeDB` will limit most of the data to the specified database, it also gets the following additional information:

- Worst queries recorded in the Query Store in the past 7 days
- Statistics information
- Index fragmentation information
- Database objects created with dangerous SET options

### Behavior changes based on plan cache data

If, the case of an instance-wide check, a database accounts for at least 3/2 of the data returned from the plan cache, the following information will also be returned for that database:

- Worst queries recorded in the Query Store in the past 7 days
- Statistics information
- Index fragmentation information

### Limiting data retrieved from the plan cache to the last x minutes

By default, the query data retrieved from the plan cache will check the contents of the entire plan cache, but you can limit that timeframe by using the `-CacheMinutesBack` parameter.\
For example, using `-CacheMinutesBack 20` will look in the plan cache for queries that have been executed in the past 20 minutes.\
The paramter also accounts for PSBlitz execution until that point and is dynamically auto-adjusted so that the desired timeframe won't be missed due to PSBlitz's added execution time.

### Note about session activity polling

I don't recommend going with values lower than 5 for -BlitzWhoDelay, especially in a production environment.

[*Back to top*](#header1)

## Output files

The output directory will be created by default in the PSBlitz directory where the PSBlitz.ps1 script lives.\
If you want to script to write the output directory to another path, use the `-OutputDir` parameter followed by the desired path (the path has to be valid otherwise PSBlitz will use the default output path).

Output directory name `[HostName]_[Instance]_[TimeStamp]` for an instance-wide check, or `[HostName]_[Instance]_[TimeStamp]_[Database]` for a database-specific check.

Deadlocks will be saved in the Deadlocks directory under the output directory.

Deadlock file naming convention - `Deadlock_[DeadlockNumber].xdl`

Execution plans will be saved in the Plans directory under the output directory.

Execution plans file naming convention:

- for plans obtained through sp_BlitzCache - `[SortOrder]_[RowNumber].sqlplan`.
- for plans obtained through sp_BlitzIndex (only available in SQL Server 2019 and above) - `MissingIndex_[MissingIndexNumber].sqlplan`.
- for plans obtained through the open transactions check - `OpenTranCurrent_[SPID].sqlplan` and/or `OpenTranRecent_[SPID].sqlplan`.
- for plans obtained through sp_BlitzQueryStore - `QueryStore_[RowNumber].sqlplan`
- for plans obtained through sp_BlitzWho - `RunningNow_[RowNumber].sqlplan`. If no query plan hash is returned by sp_BlitzWho, then 0x00 will be used.

[*Back to top*](#header1)

## Usage examples

You can run PSBlitz.ps1 by simply right-clicking on the script and then clicking on "Run With PowerShell" which will execute the script in interactive mode, prompting you for the required input.\
Note that parameters like `-DebugMode` and `-MaxTimeout` are only available in command line mode.

As of version 6.0.0 you can also run PSBlitzUI.ps1 by simply right-clicking on the script and then clicking on "Run With PowerShell". This will open a GUI form to provide input parameters instead of running it from the command line.

When using SQL authentication in the GUI, enter the SQL login in the form. PSBlitz prompts for the password in the console window after launch.

In `PSBlitzGUI.ps1`, the Options tab includes a **Remember settings for next time** checkbox, which is off by default. When enabled, GUI settings are saved to `%APPDATA%\PSBlitz\gui.json` after a successful launch and restored the next time the GUI opens. Passwords and Query Store interval dates are not saved. Unchecking the option deletes the saved settings.

You can also run PSBlitz from SQL Server Management Studio 22, using the server or database you're connected to, with the [PSBlitz SSMS extension](SSMSExtension/README.md).

Otherwise you can navigate in PowerShell to the directory where the script is and execute it by providing parameters and appropriate values.

- Examples:

1. Print the help menu

    ```PowerShell
    .\PSBlitz.ps1 ?
    ```

    or

    ```PowerShell
    .\PSBlitz.ps1 Help
    ```

    or (recommended for detailed and well-structured help info)

   ```PowerShell
   Get-Help .\PSBlitz.ps1 -Full
   ```

2. Run in GUI mode

    ```PowerShell
    .\PSBlitz.ps1 -GUI
    ```

3. Run it against the whole instance (named instance SQL01), with default checks via integrated security

    ```PowerShell
    .\PSBlitz.ps1 Server01\SQL01
    ```

4. Run it against the whole instance listening on port 1433 on host Server01, with default checks via integrated security

    ```PowerShell
    .\PSBlitz.ps1 Server01,1433
    ```

5. Run it against the whole instance, with in-depth checks via integrated security

    ```PowerSHell
    .\PSBlitz.ps1 Server01\SQL01 -InDepth
    ```

6. Run it against the whole instance, with in-depth checks via integrated security, and have sp_BlitzWho execute every 5 seconds

    ```PowerSHell
    .\PSBlitz.ps1 Server01\SQL01 -InDepth -BlitzWhoDelay 5
    ```

7. Run it with in-depth checks, limit sp_BlitzIndex, sp_BlitzCache, and sp_BlitzLock to YourDatabase only, via integrated security

    ```PowerShell
    .\PSBlitz.ps1 Server01\SQL01 -InDepth -CheckDB YourDatabase
    ```

8. Run it against the whole instance, with default checks via SQL login and password

    ```PowerShell
    .\PSBlitz.ps1 Server01\SQL01 -SQLLogin DBA1 -SQLPass SuperSecurePassword
    ```

9. Run it against a default instance residing on Server02, with in-depth checks via SQL login and password, while limmiting sp_BlitzIndex, sp_BlitzCache, and sp_BlitzLock to YourDatabase only

    ```PowerShell
    .\PSBlitz.ps1 Server02 -SQLLogin DBA1 -SQLPass SuperSecurePassword -InDepth -CheckDB YourDatabase
    ```

10. Run the same command as above, but increase execution timeout for sp_BlitzIndex, stats and index info retrieval, while also increasing delay between sp_BlitzWHo executions as well as getting more verbose console output and saving the output directory to C:\temp

    ```PowerShell
    .\PSBlitz.ps1 Server02 -SQLLogin DBA1 -SQLPass SuperSecurePassword -InDepth -CheckDB YourDatabase -MaxTimeout 1200 -BlitzWhoDelay 20 -DebugInfo -OutputDir C:\Temp
    ```

11. Run PSBlitz but return the report as HTML instead of XLSX while also creating a zip archive of the output files.

    ```PowerShell
    .\PSBlitz.ps1 Server01\SQL01 -ToHTML -ZipOutput 
    ```

12. Run it against the YourDatabase database hosted in Azure SQL DB at yourserver.database.windows.net port 1433 via SQL login and password

    ```PowerShell
    .\PSBlitz.ps1 yourserver.database.windows.net,1433:YourDatabase -SQLLogin DBA1 -SQLPass SuperSecurePassword
    ```

13. Run it against the Azure SQL Managed Instance yourserver.database.windows.net

    ```PowerShell
    .\PSBlitz.ps1 yourserver.database.windows.net -SQLLogin DBA1 -SQLPass SuperSecurePassword
    ```

14. Run it against the Azure SQL Managed Instance yourserver.database.windows.net with an in-depth check while limiting index, stats, plan cache, and database info to YourDatabase

    ```PowerShell
    .\PSBlitz.ps1 yourserver.database.windows.net -SQLLogin DBA1 -SQLPass SuperSecurePassword -InDepth -CheckDB YourDatabase
    ```

15. Run it against a default instance residing on Server02, with HTML output, in-depth checks via SQL login and password, while limmiting most checks to YourDatabase only, and also limiting the query information returned from the plan cache to the past 2 hours

    ```PowerShell
    .\PSBlitz.ps1 Server02 -SQLLogin DBA1 -SQLPass SuperSecurePassword -ToHTML -InDepth -CheckDB YourDatabase -CacheMinutesBack 120
    ```

16. Run it against the YourDatabase database hosted in Azure SQL DB using Microsoft Entra ID authentication (MFA prompt if required)

    ```PowerShell
    .\PSBlitz.ps1 yourserver.database.windows.net,1433:YourDatabase -AADAuth
    ```

17. Same as above, but specify the account and tenant explicitly

    ```PowerShell
    .\PSBlitz.ps1 yourserver.database.windows.net,1433:YourDatabase -AADAuth -AADLogin 'user@domain.com' -TenantId '00000000-0000-0000-0000-000000000000'
    ```

18. Run it against an Azure SQL Managed Instance with an in-depth check via Microsoft Entra ID authentication

    ```PowerShell
    .\PSBlitz.ps1 yourserver.database.windows.net -AADAuth -InDepth
    ```

19. Get a quick snapshot of what's happening now on the instance, and include statistics info for YourDatabase

    ```PowerShell
    .\PSBlitz.ps1 Server01\SQL01 -Now -CheckDB YourDatabase
    ```

Note that `-ServerName` is a positional parameter, so you don't necessarily have to specify the parameter's name as long as the first thing after the script's name is the instance

[*Back to top*](#header1)

## Acknowledgments

[Brent Ozar](https://www.brentozar.com/) for the SQL Server First Responder Kit.\
[Erik Darling](https://erikdarling.com/) for sp_QuickieStore.\
All contributors to this project. (at this point it's just me, lol)

[*Back to top*](#header1)

## Contributing

1. Fork the repository
2. Create a feature branch
3. Commit your changes
4. Push to the branch
5. Open a Pull Request

## Support

### Reporting Bugs

If you've ran into an error while running PSBlitz, please read [this](https://github.com/VladDBA/PSBlitz/issues/216) before opening an issue.

### Feature requests

For feature requests, open an issue with the enhancement label

[*Back to top*](#header1)

## Screenshots

![GIF](Screenshots/GIF_000.gif)
![Screenshot1](Screenshots/Img001.png)
![Screenshot2](Screenshots/Img002.png)
![Screenshot4](Screenshots/Img004.png)

### GUI

![Screenshot6](Screenshots/Img006.png)

### Default check intro page

![Screenshot5](Screenshots/Img005.png)

[*Back to top*](#header1)
