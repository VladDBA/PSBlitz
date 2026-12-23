/*
	Part of PSBlitz - https://github.com/VladDBA/PSBlitz
	License - https://github.com/VladDBA/PSBlitz/blob/main/LICENSE
    Script to run instance wide security check for misconfiguration that might be causing security issues. This is not an exhaustive list of all possible security misconfigurations, 
    but it covers some of the most common ones.
    
    Copyright (c) 2026 Vlad Drumea - <https://vladdba.com/>

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:
    
    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.
    
    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
*/
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
SET STATISTICS XML OFF;
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;

/*
Variables
*/
DECLARE @xp_cmdshell_init_state BIT,
        @crlf                   NVARCHAR(5) = NCHAR(13) + NCHAR(10),
        @sql                    NVARCHAR(MAX),
        /*using sys.dm_os_host_info would be simpler, but I want this to work on pre-2017 instances too*/
        @OS                     VARCHAR(10) = (SELECT CASE
                    WHEN LOWER(@@VERSION) LIKE '%linux%' THEN 'linux'
                    WHEN LOWER(@@VERSION) LIKE '%windows%' THEN 'windows'
                    ELSE 'huh?'
                  END),
        @instance_name          NVARCHAR(128),
        @machine_name           NVARCHAR(128) = CAST(SERVERPROPERTY('MachineName') AS NVARCHAR(128)),
        /*ProductMajorVersion is NULL on older builds, so derive the major version from ProductVersion instead*/
        @version                TINYINT = ISNULL(CAST(PARSENAME(CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(128)), 4) AS TINYINT), 0),
        @is_sysadmin            BIT = 0,
        @can_view_all_logins    BIT = 0,
        @can_view_password_hash BIT = 0,
        @db_name                NVARCHAR(128),
        @quoted_db_name         NVARCHAR(130),
        @safe_for_ppc           BIT,
        @ext_rest_endpoint_enabled BIT = 0,
        @clr_enabled            BIT = 0,
        @clr_strict_security    BIT = 0,
        @error_message           NVARCHAR(4000),
        @error_number            INT,
        @engine_edition TINYINT = (SELECT CAST(SERVERPROPERTY('EngineEdition') AS TINYINT));

IF ( @OS = 'huh?' AND @engine_edition <> 8)
  BEGIN
      RAISERROR ('Cannot detect host OS',16,1) WITH NOWAIT;

      RETURN;
  END;

SELECT @is_sysadmin = ISNULL(IS_SRVROLEMEMBER(N'sysadmin'), 0);

/*without this visibility sys.server_principals only returns the caller's own principals, which would make every login look like it doesn't exist*/
SELECT @can_view_all_logins = CASE
                                WHEN @is_sysadmin = 1
                                      OR HAS_PERMS_BY_NAME(NULL, NULL, 'VIEW ANY DEFINITION') = 1
                                      OR HAS_PERMS_BY_NAME(NULL, NULL, 'VIEW ANY SECURITY DEFINITION') = 1 THEN 1
                                ELSE 0
                              END;

SELECT @can_view_password_hash = CASE
                                   WHEN @is_sysadmin = 1 THEN 1
                                   WHEN @version >= 16
                                        AND HAS_PERMS_BY_NAME(NULL, NULL, 'VIEW ANY CRYPTOGRAPHICALLY SECURED DEFINITION') = 1 THEN 1
                                   WHEN @version < 16
                                        AND HAS_PERMS_BY_NAME(NULL, NULL, 'CONTROL SERVER') = 1 THEN 1
                                   ELSE 0
                                 END;

SELECT @instance_name = ISNULL(CAST(SERVERPROPERTY('InstanceName') AS NVARCHAR(128)), @@SERVERNAME);

/*
Temp table setup
*/
/*Results*/
IF OBJECT_ID('tempdb..#Results') IS NOT NULL
  BEGIN
      DROP TABLE #Results;
  END;

CREATE TABLE #Results
  (
     [Id]               INT NOT NULL IDENTITY(1, 1) PRIMARY KEY CLUSTERED,
     /*internal identifier of the check that produced the row, never returned in the output*/
     [CheckID]        SMALLINT NOT NULL,
     [Priority]       TINYINT,
     [Findings Group] VARCHAR(60),
     [Finding]          NVARCHAR(200),
     [Database]       NVARCHAR(128),
     [Details]        NVARCHAR(MAX),
     [Recommendation] NVARCHAR(2000),
     [URL]            NVARCHAR(400),
     [FindingHL] AS ISNULL(N'<a href=''' + [URL]
               + N''' target=''_blank''>' + [Finding] + N'</a>', [Finding])
  );

/*Several checks silently return nothing (or false positives) without sysadmin, so make that visible up front*/
IF ( @is_sysadmin = 0 )
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      VALUES      (900,
                   0,
                   'Incomplete Results',
                   N'Checks executed without sysadmin privileges',
                   N'The security checks were executed as ' + QUOTENAME(SUSER_SNAME())
                   + N', which is not a member of the sysadmin role.' + @crlf
                   + N'The following checks are either skipped or may return incomplete results: local Administrators group membership, service account privileges,'
                   + @crlf
                   + N'weak password detection, failed login auditing, server audit coverage and error log retention, SQL Server Agent jobs, orphaned database users and invalid database owners (these need visibility over all logins),'
                   + @crlf
                   + N'and database level checks for databases the login cannot access.',
                   N'Re-run the security checks using a login that is a member of the sysadmin role to get a complete picture.',
                   NULL);
  END;

/*Password candidates*/
IF OBJECT_ID('tempdb..#PassCandidates') IS NOT NULL
  BEGIN
      DROP TABLE #PassCandidates;
  END;

CREATE TABLE #PassCandidates
  (
     [Candidates]      NVARCHAR(128),
     [CandidateSource] VARCHAR(100)
  );

INSERT INTO #PassCandidates
            ([Candidates],
             [CandidateSource])
VALUES      ('123456','Common password'),
            ('admin','Common password'),
            ('12345678','Common password'),
            ('123456789','Common password'),
            ('12345','Common password'),
            ('password','Common password'),
            ('Aa123456','Common password'),
            ('1234567890','Common password'),
            ('Pass@123','Common password'),
            ('admin123','Common password'),
            ('1234567','Common password'),
            ('123123','Common password'),
            ('111111','Common password'),
            ('12345678910','Common password'),
            ('P@ssw0rd','Common password'),
            ('Password','Common password'),
            ('Aa@123456','Common password'),
            ('admintelecom','Common password'),
            ('Admin@123','Common password'),
            ('112233','Common password'),
            ('','Blank password');

IF OBJECT_ID('tempdb..#FoundPasswords') IS NOT NULL
  BEGIN
      DROP TABLE #FoundPasswords;
  END;

CREATE TABLE #FoundPasswords
  (
     [LoginName]      NVARCHAR(128),
     [FoundPassword]  NVARCHAR(128),
     [PasswordSource] VARCHAR(100)
  );

IF OBJECT_ID('tempdb..#Databases') IS NOT NULL
  BEGIN
      DROP TABLE #Databases;
  END;

CREATE TABLE #Databases
  (
     [ID]     INT NOT NULL PRIMARY KEY CLUSTERED,
     [DBName] NVARCHAR(128),
     [SFPPC]  BIT NOT NULL DEFAULT 0
  );

/*
Instance configuration and objects
*/
/*checks we can only do on Windows*/
IF ( @OS = 'windows' )
  BEGIN
      DECLARE @has_proxy_account            BIT = 0,
              @proxy_is_admin               BIT = 0,
              @local_admins_group_name      NVARCHAR(256),
              @sql_svc                      NVARCHAR(256),
              @sql_svc_account              NVARCHAR(256),
              @sql_svc_account_norm         NVARCHAR(256),
              @sql_svc_is_admin             BIT = 0,
              @sql_svc_is_localsystem       BIT = 0,
              @sql_agent_svc                NVARCHAR(256),
              @sql_agent_svc_account        NVARCHAR(256),
              @sql_agent_svc_account_norm   NVARCHAR(256),
              @sql_agent_svc_is_admin       BIT = 0,
              @sql_agent_svc_is_localsystem BIT = 0,
              @proxy_win_user               NVARCHAR(256) = NULL,
              @proxy_win_user_norm          NVARCHAR(256) = NULL,
              @could_not_get_local_admins   BIT = 0,
              @default_engine_account       NVARCHAR(160),
              @default_agent_account        NVARCHAR(160),
              @xp_priority                  TINYINT,
              @xp_finding                   NVARCHAR(200),
              @xp_details                   NVARCHAR(MAX),
              @xp_recommendation            NVARCHAR(2000),
              @cmd                          NVARCHAR(300),
              @first_member_id              INT,
              @last_member_id               INT;
      DECLARE @LocalAdmins TABLE
        (
           [ID]              INT NOT NULL IDENTITY(1, 1),
           [WinUserName]     NVARCHAR(1000),
           [WinUserType]     NVARCHAR(8),
           [Privilege]       NVARCHAR(9),
           [MappedLoginName] NVARCHAR(256),
           [PermissionPath]  NVARCHAR(256),
           [NormalizedName]  NVARCHAR(1000)
        );

      /*default virtual accounts differ between default and named instances*/
      IF SERVERPROPERTY('InstanceName') IS NULL
        BEGIN
            SELECT @default_engine_account = N'NT Service\MSSQLSERVER',
                   @default_agent_account = N'NT Service\SQLSERVERAGENT';
        END;
      ELSE
        BEGIN
            SELECT @default_engine_account = N'NT Service\MSSQL$' + @instance_name,
                   @default_agent_account = N'NT Service\SQLAgent$' + @instance_name;
        END;

      /*get sql server svc info - requires VIEW SERVER STATE, so it can fail for non-sysadmin callers*/
      BEGIN TRY
          SELECT @sql_svc = [servicename],
                 @sql_svc_account = [service_account],
                 @sql_svc_is_localsystem = CASE
                                             WHEN LOWER([service_account]) IN ( N'localsystem', N'nt authority\system' ) THEN 1
                                             ELSE 0
                                           END
          FROM   [sys].[dm_server_services]
          WHERE  [servicename] LIKE N'SQL Server%'
                 AND [servicename] NOT LIKE N'SQL Server%Agent%';

          SELECT @sql_agent_svc = [servicename],
                 @sql_agent_svc_account = [service_account],
                 @sql_agent_svc_is_localsystem = CASE
                                                   WHEN LOWER([service_account]) IN ( N'localsystem', N'nt authority\system' ) THEN 1
                                                   ELSE 0
                                                 END
          FROM   [sys].[dm_server_services]
          WHERE  [servicename] LIKE N'SQL Server%Agent%';
      END TRY
      BEGIN CATCH
          SELECT @error_message = ERROR_MESSAGE(),
                 @error_number = ERROR_NUMBER();

          INSERT INTO #Results
                      ([CheckID], [Priority], [Findings Group], [Finding], [Details], [Recommendation])
          SELECT [CheckID], 50,
                 CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN [Findings Group] ELSE 'Check Failed' END,
                 [Finding] + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                 N'Could not read SQL Server service information: ' + @error_message,
                 N'Grant the required server state permission or run the checks as sysadmin.'
          FROM   (VALUES (503, 'Excessive Privileges', N'SQL Server Agent service using built-in elevated account'),
                         (504, 'Excessive Privileges', N'SQL Server service using built-in elevated account'),
                         (505, 'Excessive Privileges', N'SQL Server service account in sysadmin'),
                         (506, 'Remote Code Execution', N'SQL Server Agent job executing OS commands')) AS [checks] ([CheckID], [Findings Group], [Finding]);
      END CATCH;

      /*local accounts show up as "user" via net localgroup and as "HOST\user" via xp_logininfo,
      while service accounts can be configured as ".\user" or "HOST\user" - normalize all of them to "user" for comparisons*/
      SELECT @sql_svc_account_norm = LOWER(CASE
                                             WHEN @sql_svc_account LIKE N'.\%' THEN SUBSTRING(@sql_svc_account, 3, 256)
                                             WHEN LEFT(@sql_svc_account, LEN(@machine_name) + 1) = @machine_name + N'\' THEN SUBSTRING(@sql_svc_account, LEN(@machine_name) + 2, 256)
                                             ELSE @sql_svc_account
                                           END),
             @sql_agent_svc_account_norm = LOWER(CASE
                                                   WHEN @sql_agent_svc_account LIKE N'.\%' THEN SUBSTRING(@sql_agent_svc_account, 3, 256)
                                                   WHEN LEFT(@sql_agent_svc_account, LEN(@machine_name) + 1) = @machine_name + N'\' THEN SUBSTRING(@sql_agent_svc_account, LEN(@machine_name) + 2, 256)
                                                   ELSE @sql_agent_svc_account
                                                 END);

      SELECT @xp_cmdshell_init_state = COUNT(1)
      FROM   sys.[configurations]
      WHERE  [name] = 'xp_cmdshell'
             AND [value_in_use] = 1;

      /*
      Build the list of local Administrators group members. Both options require sysadmin.
      Preferred: xp_cmdshell when it's already enabled (no side effects).
      Fallback: temporarily create the BUILTIN\Administrators login inside a transaction, use xp_logininfo, then roll back.
      */
      IF ( @is_sysadmin = 0 )
        BEGIN
            SET @could_not_get_local_admins = 1;

            INSERT INTO #Results
                        ([CheckID], [Priority], [Findings Group], [Finding], [Details], [Recommendation])
            VALUES      (501, 50, 'Excessive Privileges', N'Member of local Administrators group - skipped',
                         N'Check skipped because the login is not a member of sysadmin.',
                         N'Run the checks as sysadmin.'),
                        (502, 50, 'Excessive Privileges', N'Service account in Administrators group - skipped',
                         N'Check skipped because the login is not a member of sysadmin.',
                         N'Run the checks as sysadmin.');
        END;

      IF ( @xp_cmdshell_init_state = 1
           AND @is_sysadmin = 1 )
        BEGIN
            /*detect the administrators group based on SID so we don't have issues with different languages*/
            IF OBJECT_ID('tempdb..#LocalAdminGroupName') IS NOT NULL
              BEGIN
                  DROP TABLE #LocalAdminGroupName;
              END;

            CREATE TABLE #LocalAdminGroupName
              (
                 [ID]        INT NOT NULL IDENTITY(1, 1),
                 [GroupName] NVARCHAR(1000)
              );

            SET @cmd = N'wmic group where "sid=''S-1-5-32-544''" get name /format:list';

            INSERT INTO #LocalAdminGroupName
                        ([GroupName])
            EXEC /**/xp_cmdshell/**/ @cmd/* added comments around command since some 
            firewalls block this string TL 20210221 */;

            /*the relevant row has the format Name=Administrators, the rest is noise*/
            SELECT @local_admins_group_name = REPLACE(REPLACE(RTRIM(LTRIM([GroupName])), NCHAR(13), N''), NCHAR(10), N'')
            FROM   #LocalAdminGroupName
            WHERE  [GroupName] LIKE N'%Name=%';

            SELECT @local_admins_group_name = SUBSTRING(@local_admins_group_name, CHARINDEX(N'=', @local_admins_group_name) + 1, LEN(@local_admins_group_name));

            /*wmic has been removed from recent Windows builds, so fall back to PowerShell*/
            IF ( @local_admins_group_name IS NULL
                  OR @local_admins_group_name = N'' )
              BEGIN
                  TRUNCATE TABLE #LocalAdminGroupName;

                  SET @cmd = N'powershell -NoProfile -NonInteractive -Command "(Get-LocalGroup -SID S-1-5-32-544).Name"';

                  INSERT INTO #LocalAdminGroupName
                              ([GroupName])
                  EXEC /**/xp_cmdshell/**/ @cmd;

                  /*a successful call returns exactly one non-empty line, anything else is an error message*/
                  IF ( (SELECT COUNT(1)
                        FROM   #LocalAdminGroupName
                        WHERE  [GroupName] IS NOT NULL) = 1 )
                    BEGIN
                        SELECT @local_admins_group_name = REPLACE(REPLACE(RTRIM(LTRIM([GroupName])), NCHAR(13), N''), NCHAR(10), N'')
                        FROM   #LocalAdminGroupName
                        WHERE  [GroupName] IS NOT NULL;
                    END;
              END;

            /*final fallback*/
            IF ( @local_admins_group_name IS NULL
                  OR @local_admins_group_name = N'' )
              BEGIN
                  SET @local_admins_group_name = N'Administrators';
              END;

            SET @cmd = N'net localgroup "' + @local_admins_group_name + N'"';

            INSERT INTO @LocalAdmins
                        ([WinUserName])
            EXEC /**/xp_cmdshell/**/ @cmd /* added comments around command since some 
            firewalls block this string TL 20210221 */;

            /*the members list sits between the dashed separator line and the status message that precedes the first empty line*/
            SELECT @first_member_id = MIN([ID])
            FROM   @LocalAdmins
            WHERE  [WinUserName] LIKE N'----%';

            SELECT @last_member_id = MIN([ID]) - 2
            FROM   @LocalAdmins
            WHERE  [ID] > @first_member_id
                   AND [WinUserName] IS NULL;

            IF ( @first_member_id IS NULL
                  OR @last_member_id IS NULL
                  OR @last_member_id <= @first_member_id )
              BEGIN
                  SET @could_not_get_local_admins = 1;

                  DELETE FROM @LocalAdmins;
              END;
            ELSE
              BEGIN
                  DELETE FROM @LocalAdmins
                  WHERE  [ID] <= @first_member_id
                          OR [ID] > @last_member_id;

                  UPDATE @LocalAdmins
                  SET    [WinUserName] = RTRIM(LTRIM([WinUserName]));
              END;

            DROP TABLE #LocalAdminGroupName;
        END; /*xp_cmdshell enabled*/

      IF ( @xp_cmdshell_init_state = 0
           AND @is_sysadmin = 1 )
        BEGIN
            /*if xp_cmdshell isn't enabled, we'll be a bit sneaky about seeing who is in the local admin group*/
            BEGIN TRY
                BEGIN TRANSACTION;

                IF NOT EXISTS (SELECT 1
                               FROM   sys.[server_principals]
                               WHERE  LOWER([name]) = N'builtin\administrators')
                  BEGIN
                      CREATE LOGIN [BUILTIN\Administrators] FROM WINDOWS WITH DEFAULT_DATABASE = [master];
                  END;

                INSERT @LocalAdmins
                       ([WinUserName],
                        [WinUserType],
                        [Privilege],
                        [MappedLoginName],
                        [PermissionPath])
                EXECUTE xp_logininfo
                  'BUILTIN\Administrators',
                  'members';
            END TRY
            BEGIN CATCH
                SET @could_not_get_local_admins = 1;

                DELETE FROM @LocalAdmins;
            END CATCH;

            IF @@TRANCOUNT > 0
              BEGIN
                  ROLLBACK TRANSACTION;
              END;
        END; /*xp_cmdshell disabled*/

      UPDATE @LocalAdmins
      SET    [NormalizedName] = LOWER(CASE
                                        WHEN [WinUserName] LIKE N'.\%' THEN SUBSTRING([WinUserName], 3, 1000)
                                        WHEN LEFT([WinUserName], LEN(@machine_name) + 1) = @machine_name + N'\' THEN SUBSTRING([WinUserName], LEN(@machine_name) + 2, 1000)
                                        ELSE [WinUserName]
                                      END);

      /* at this point we either have a list of members of the local admin group or we know that we couldn't get it */
      IF ( @could_not_get_local_admins = 0 )
        BEGIN
            IF ( @sql_svc_is_localsystem = 0 )
              BEGIN
                  SELECT @sql_svc_is_admin = CASE
                                               WHEN EXISTS (SELECT 1
                                                            FROM   @LocalAdmins
                                                            WHERE  [NormalizedName] = @sql_svc_account_norm) THEN 1
                                               ELSE 0
                                             END;
              END;

            IF ( @sql_agent_svc_account IS NOT NULL
                 AND @sql_agent_svc_is_localsystem = 0 )
              BEGIN
                  SELECT @sql_agent_svc_is_admin = CASE
                                                     WHEN EXISTS (SELECT 1
                                                                  FROM   @LocalAdmins
                                                                  WHERE  [NormalizedName] = @sql_agent_svc_account_norm) THEN 1
                                                     ELSE 0
                                                   END;
              END;
        END;
      ELSE IF ( @is_sysadmin = 1 )
        BEGIN
            INSERT INTO #Results
                        ([CheckID],
                         [Priority],
                         [Findings Group],
                         [Finding],
                         [Details],
                         [Recommendation],
                         [URL])
            VALUES      (501,
                         50,
                         'Check Failed',
                         N'Could not enumerate local Administrators group members',
                         N'The members of the Windows local Administrators group could not be retrieved via '
                         + CASE
                             WHEN @xp_cmdshell_init_state = 1 THEN N'xp_cmdshell (net localgroup).'
                             ELSE N'xp_logininfo (creating the BUILTIN\Administrators login is likely blocked by a DDL trigger or policy).'
                           END + @crlf
                         + N'Findings that depend on this information (local admins, service accounts being local admins, xp_cmdshell privilege level) are incomplete.',
                         N'Manually review the members of the local Administrators group on the host and check if the SQL Server service accounts are among them.',
                         N'https://vladdba.com/AdministratorsToSysadmin');
        END;

      /*xp_cmdshell findings*/
      IF ( @xp_cmdshell_init_state = 1 )
        BEGIN
            SELECT @has_proxy_account = COUNT(1)
            FROM   sys.[credentials]
            WHERE  [name] = N'##xp_cmdshell_proxy_account##';

            IF ( @has_proxy_account = 1 )
              BEGIN
                  SELECT @proxy_win_user = [credential_identity]
                  FROM   sys.[credentials]
                  WHERE  [name] = N'##xp_cmdshell_proxy_account##';

                  SET @proxy_win_user_norm = LOWER(CASE
                                                     WHEN @proxy_win_user LIKE N'.\%' THEN SUBSTRING(@proxy_win_user, 3, 256)
                                                     WHEN LEFT(@proxy_win_user, LEN(@machine_name) + 1) = @machine_name + N'\' THEN SUBSTRING(@proxy_win_user, LEN(@machine_name) + 2, 256)
                                                     ELSE @proxy_win_user
                                                   END);

                  SELECT @proxy_is_admin = CASE
                                             WHEN EXISTS (SELECT 1
                                                          FROM   @LocalAdmins
                                                          WHERE  [NormalizedName] = @proxy_win_user_norm) THEN 1
                                             ELSE 0
                                           END;
              END;

            IF ( 1 IN ( @sql_svc_is_admin, @sql_svc_is_localsystem )
                 AND @has_proxy_account = 1
                 AND @proxy_is_admin = 0 )
              BEGIN
                  SELECT @xp_priority = 1,
                         @xp_finding = N'xp_cmdshell enabled - sysadmin privileged OS access',
                         @xp_details = N'xp_cmdshell is enabled with the proxy account '
                                       + QUOTENAME(@proxy_win_user, N'"')
                                       + N' configured for non-sysadmin users, which '
                                       + CASE
                                           WHEN @could_not_get_local_admins = 1 THEN N'may or may not be a member of the local Administrators group (membership could not be verified).'
                                           ELSE N'does not appear to be a member of the local Administrators group.'
                                         END
                                       + @crlf
                                       + N'However, sysadmin members always bypass the proxy and execute xp_cmdshell as the SQL Server service account '
                                       + QUOTENAME(ISNULL(@sql_svc_account, N'unknown'), N'"')
                                       + N' which is '
                                       + CASE
                                           WHEN @sql_svc_is_admin = 1 THEN N'a member of the local Administrators group - meaning any sysadmin can do anything on the host via xp_cmdshell.'
                                           ELSE N'the most powerful Windows account - meaning any sysadmin can do absolutely anything on the host via xp_cmdshell.'
                                         END,
                         @xp_recommendation = N'See service account related findings for specific recommendations.';
              END;
            ELSE IF ( ( 1 IN ( @sql_svc_is_admin, @sql_svc_is_localsystem )
                        AND @has_proxy_account = 0 )
                       OR @proxy_is_admin = 1 )
              BEGIN
                  SELECT @xp_priority = 1,
                         @xp_finding = N'xp_cmdshell enabled - privileged OS access',
                         @xp_details = N'xp_cmdshell is enabled and interacting with the OS as the '
                                       + CASE
                                           WHEN @has_proxy_account = 1 THEN N'proxy account ' + QUOTENAME(@proxy_win_user, N'"')
                                           ELSE N'SQL Server service account ' + QUOTENAME(ISNULL(@sql_svc_account, N'unknown'), N'"')
                                         END
                                       + @crlf + N'which is '
                                       + CASE
                                           WHEN 1 IN ( @sql_svc_is_admin, @proxy_is_admin ) THEN N'a member of the local Administrators group - meaning that anyone who can use xp_cmdshell can do anything on the host.'
                                           ELSE N'the most powerful Windows account - meaning that anyone who can use xp_cmdshell can do absolutely anything on the host.'
                                         END,
                         @xp_recommendation = CASE
                                                WHEN @has_proxy_account = 1 THEN N'Disable xp_cmdshell. If you really need it, remove '
                                                                                 + QUOTENAME(@proxy_win_user, N'"')
                                                                                 + N' from the local Administrators group,'
                                                                                 + @crlf
                                                                                 + N'limit OS level permissions and ensure thorough control and audit of the executed code.'
                                                ELSE N'If you really need xp_cmdshell, configure it with a proxy account, limited OS level permissions and thorough control and audit of the executed code.'
                                                     + @crlf
                                                     + N'See service account related findings for specific recommendations.'
                                              END;
              END;
            ELSE IF ( @could_not_get_local_admins = 1 )
              BEGIN
                  SELECT @xp_priority = 2,
                         @xp_finding = N'xp_cmdshell enabled',
                         @xp_details = N'xp_cmdshell is enabled and interacting with the OS as the '
                                       + CASE
                                           WHEN @has_proxy_account = 1 THEN N'proxy account ' + QUOTENAME(@proxy_win_user, N'"') + N' for non-sysadmin users and as the SQL Server service account '
                                                                            + QUOTENAME(ISNULL(@sql_svc_account, N'unknown'), N'"') + N' for sysadmin members.'
                                           ELSE N'SQL Server service account ' + QUOTENAME(ISNULL(@sql_svc_account, N'unknown'), N'"') + N'.'
                                         END
                                       + @crlf
                                       + N'Local Administrators group membership could not be verified, so the actual level of OS access is unknown.'
                                       + @crlf
                                       + N'Anyone who can use xp_cmdshell will interact with the OS with the same permissions as the account it runs under.',
                         @xp_recommendation = N'If you really need xp_cmdshell, configure it with a proxy account, limited OS level permissions and thorough control and audit of the executed code.'
                                              + @crlf
                                              + N'Verify that neither the service account nor the proxy account are members of the local Administrators group.';
              END;
            ELSE IF ( @has_proxy_account = 0 )
              BEGIN
                  SELECT @xp_priority = 2,
                         @xp_finding = N'xp_cmdshell enabled - SQL Server service account',
                         @xp_details = N'xp_cmdshell is enabled and interacting with the OS as the SQL Server service account '
                                       + QUOTENAME(ISNULL(@sql_svc_account, N'unknown'), N'"') + @crlf
                                       + N'which does not appear to be a member of the local Administrators group.'
                                       + @crlf
                                       + N'Anyone who can use xp_cmdshell will interact with the same permissions as the service account.'
                                       + @crlf
                                       + N'This means they will also be able to read/modify/delete database and backup files belonging to this instance.',
                         @xp_recommendation = N'If you really need xp_cmdshell, configure it with a proxy account, limited OS level permissions and thorough control and audit of the executed code.';
              END;
            ELSE
              BEGIN
                  SELECT @xp_priority = 3,
                         @xp_finding = N'xp_cmdshell enabled - proxy account',
                         @xp_details = N'xp_cmdshell is enabled and interacting with the OS as the proxy account '
                                       + QUOTENAME(@proxy_win_user, N'"') + @crlf
                                       + N'which does not appear to be a member of the local Administrators group.'
                                       + @crlf
                                       + N'Note: sysadmin members bypass the proxy account and always execute xp_cmdshell as the SQL Server service account '
                                       + QUOTENAME(ISNULL(@sql_svc_account, N'unknown'), N'"')
                                       + N', which has read/write access to database and backup files.',
                         @xp_recommendation = N'You should still make sure that the proxy account has very limited permissions and file system access,'
                                              + @crlf
                                              + N'and you have full control and audit of the code that gets executed via xp_cmdshell.';
              END;

            INSERT INTO #Results
                        ([CheckID],
                         [Priority],
                         [Findings Group],
                         [Finding],
                         [Details],
                         [Recommendation],
                         [URL])
            VALUES      (101,
                         @xp_priority,
                         'Remote Code Execution',
                         @xp_finding,
                         @xp_details,
                         @xp_recommendation,
                         N'https://vladdba.com/xp-cmdshell');

            /*if a proxy account is set up then check if low-priv users have execute on xp_cmdshell*/
            IF ( @has_proxy_account = 1 )
              BEGIN
                  INSERT INTO #Results
                              ([CheckID],
                               [Priority],
                               [Database],
                               [Findings Group],
                               [Finding],
                               [Details],
                               [Recommendation],
                               [URL])
                  SELECT 209,
                         1,
                         N'master',
                         'Excessive Privileges',
                         N'Execute permission on xp_cmdshell',
                         N'The database user ' + QUOTENAME([dp].[name])
                         + N' has explicit EXECUTE permission on xp_cmdshell'
                         + CASE
                             WHEN [perm].[state] = 'W' THEN N' (WITH GRANT OPTION).'
                             ELSE N'.'
                           END
                         + @crlf
                         + N'Users with EXECUTE permission on xp_cmdshell will interact with the OS as ' + QUOTENAME(@proxy_win_user, N'"') + N'.'
                         + @crlf
                         + N'The only guardrail in this case is the level of privilege that the proxy account has at the OS level.',
                         N'Revoke the EXECUTE permission on xp_cmdshell from ' + QUOTENAME([dp].[name]) + N' and, if xp_cmdshell is really needed,'
                         + @crlf
                         + N' ensure you have full control over the code that ' + QUOTENAME([dp].[name]) + N' can run via xp_cmdshell.',
                         N'https://vladdba.com/xp-cmdshell'
                  FROM   master.sys.[database_permissions] [perm]
                         INNER JOIN master.sys.[database_principals] [dp]
                                 ON [perm].[grantee_principal_id] = [dp].[principal_id]
                  WHERE  [perm].[class] = 1
                         AND [perm].[type] = 'EX'
                         AND [perm].[state] IN ( 'G', 'W' )
                         AND [perm].[major_id] = OBJECT_ID(N'master.sys.xp_cmdshell');
              END;
        END; /*xp_cmdshell findings*/

      /*Win users that are in the Administrators group (except svc accounts)*/
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      SELECT 501,
             1,
             'Excessive Privileges',
             N'Member of local Administrators group',
             N'The '
             + ISNULL(CAST([WinUserType] AS NVARCHAR(256)) + N' ', N'user/group ')
             + [WinUserName]
             + N' is a member of the Windows local Administrators group.'
             + @crlf
             + N'Members of the Windows local Administrators group on the SQL Server host can add themselves to the sysadmin role at any time, even if they are not currently in it.'
             + @crlf
             + N'This represents an uncontrolled privilege escalation path that bypasses SQL Server permission management entirely.',
             N'Assess which of these users/groups really need to be members of the Administrators group, remove any users/groups that shouldn''t be there',
             N'https://vladdba.com/AdministratorsToSysadmin'
      FROM   @LocalAdmins
      WHERE  [NormalizedName] NOT IN ( ISNULL(@sql_svc_account_norm, N''), ISNULL(@sql_agent_svc_account_norm, N'') );

      /*Service accounts are privileged accounts - admins*/
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      SELECT 502,
             1,
             'Excessive Privileges',
             N'SQL Server'
             + CASE
                 WHEN [NormalizedName] = @sql_agent_svc_account_norm THEN N' Agent'
                 ELSE N''
               END
             + ' service account in Administrators group',
             N'The ' + [WinUserName]
             + N' service account is a member of the local Administrators group.'
             + @crlf + N'Any login that can '
             + CASE
                 WHEN [NormalizedName] = @sql_agent_svc_account_norm THEN N'create and run jobs'
                 ELSE N'execute xp_cmdshell'
               END
             + N' can run commands with local administrator privileges on the host OS.',
             N'Remove the service account from the local Administrators group and adhere to the principle of least privilege.',
             N'https://vladdba.com/SQLServerSvcAccount'
      FROM   @LocalAdmins
      WHERE  [NormalizedName] IN ( ISNULL(@sql_svc_account_norm, N''), ISNULL(@sql_agent_svc_account_norm, N'') )
      UNION ALL
      SELECT 503,
             1,
             'Excessive Privileges',
             N'SQL Server Agent service using built-in elevated account',
             N'Running SQL Server Agent as '
             + @sql_agent_svc_account
             + N' means any Agent job step that runs OS commands executes with full system privileges on the host.'
             + @crlf
             + N'Anyone who can create or modify a job can take complete control of the host server.',
             N'Use SQL Server Configuration Manager to switch the service account to either the default one "'
             + @default_agent_account
             + N'" or to a dedicated local/domain account with a strong password and minimal privileges.',
             N'https://vladdba.com/SQLServerSvcAccount'
      WHERE  @sql_agent_svc_account IS NOT NULL
             AND @sql_agent_svc_is_localsystem = 1
      UNION ALL
      SELECT 504,
             1,
             'Excessive Privileges',
             N'SQL Server service using built-in elevated account',
             N'Running SQL Server as '
             + @sql_svc_account
             + N' means the service has full system privileges on the host.'
             + @crlf
             + N'Any user who can execute xp_cmdshell, either legitimately or as a result of privilege escalation to sysadmin, can run arbitrary OS commands with unrestricted system privileges.',
             N'Use SQL Server Configuration Manager to switch the service account to either the default one "'
             + @default_engine_account
             + N'" or to a dedicated local/domain account with a strong password and minimal privileges.',
             N'https://vladdba.com/SQLServerSvcAccount'
      WHERE  @sql_svc_is_localsystem = 1;

      /*agent jobs running OS commands - priority bumped up when svc account is high privilege account*/
      IF ( @sql_agent_svc_account IS NOT NULL )
        BEGIN
            BEGIN TRY
                INSERT INTO #Results
                            ([CheckID],
                             [Priority],
                             [Findings Group],
                             [Finding],
                             [Details],
                             [Recommendation],
                             [URL])
                SELECT 506                                           AS [CheckID],
                       CASE
                         WHEN [js].[subsystem] <> N'TSQL'
                              AND [px].[proxy_id] IS NULL
                              AND 1 IN ( @sql_agent_svc_is_localsystem, @sql_agent_svc_is_admin ) THEN 1
                         ELSE 2
                       END                                           AS [Priority],
                       'Remote Code Execution'                       AS [Findings Group],
                       N'SQL Server Agent job executing OS commands' AS [Finding],
                       N'Agent job "' + [j].[name] + N'"'
                       + CASE
                           WHEN [j].[enabled] = 0 THEN N' (currently disabled)'
                           ELSE N''
                         END
                       + N' executes commands at the OS level via '
                       + CASE
                           WHEN [js].[subsystem] = N'TSQL'
                                AND [js].[command] LIKE N'%xp_cmdshell%' THEN N'xp_cmdshell in a T-SQL step'
                           WHEN [js].[subsystem] = N'TSQL' THEN N'OLE Automation procedures in a T-SQL step'
                           ELSE N'the ' + [js].[subsystem] + N' subsystem'
                         END
                       + N' in step "' + [js].[step_name] + N'".'
                       + CASE
                           WHEN [js].[subsystem] <> N'TSQL' THEN @crlf + N'The step runs as '
                                                                 + CASE
                                                                     WHEN [px].[proxy_id] IS NOT NULL THEN N'the proxy "' + [px].[name] + N'" (credential identity "' + ISNULL([c].[credential_identity], N'unknown') + N'").'
                                                                     ELSE N'the SQL Server Agent service account "' + @sql_agent_svc_account + N'".'
                                                                   END
                           ELSE N''
                         END
                       + CASE
                           WHEN [js].[command] LIKE N'%.ps1%'
                                 OR [js].[command] LIKE N'%.bat%'
                                 OR [js].[command] LIKE N'%.py%' THEN @crlf
                                                                  + N'It also appears that the step executes at least one '
                                                                  + CASE
                                                                      WHEN [js].[command] LIKE N'%.ps1%' THEN N'PowerShell'
                                                                      WHEN [js].[command] LIKE N'%.bat%' THEN N'Batch'
                                                                      WHEN [js].[command] LIKE N'%.py%' THEN N'Python'
                                                                    END
                                                                  + N' script.'
                           ELSE N''
                         END
                       + CASE
                           WHEN [js].[subsystem] <> N'TSQL'
                                AND [px].[proxy_id] IS NULL
                                AND 1 IN ( @sql_agent_svc_is_localsystem, @sql_agent_svc_is_admin ) THEN @crlf
                                                                                                        + N'Note: This finding gets a priority bump because your SQL Server Agent service account is '
                                                                                                        + CASE
                                                                                                            WHEN @sql_agent_svc_is_admin = 1 THEN N'a member of the local Administrators group.'
                                                                                                            ELSE @sql_agent_svc_account + N'.'
                                                                                                          END
                           ELSE N''
                         END                                         AS [Details],
                       CASE
                         WHEN [js].[command] LIKE N'%.ps1%'
                               OR [js].[command] LIKE N'%.bat%'
                               OR [js].[command] LIKE N'%.py%' THEN N'Make sure you know exactly what those scripts do and that it''s nothing malicious.'
                                                                + @crlf
                                                                + N'If they''re required, limit who can make changes to them, and always have changes go through a review process.'
                         ELSE N'Make sure you know exactly what the code does and that it''s nothing malicious.'
                       END                                           AS [Recommendation],
                       NULL                                          AS [URL]
                FROM   msdb.dbo.[sysjobs] AS [j]
                       INNER JOIN msdb.dbo.[sysjobsteps] AS [js]
                               ON [j].[job_id] = [js].[job_id]
                       LEFT JOIN msdb.dbo.[sysproxies] AS [px]
                              ON [js].[proxy_id] = [px].[proxy_id]
                       LEFT JOIN sys.[credentials] AS [c]
                              ON [px].[credential_id] = [c].[credential_id]
                WHERE  ( [js].[subsystem] IN ( N'PowerShell', N'CmdExec' )
                          OR ( [js].[subsystem] = N'TSQL'
                               AND ( [js].[command] LIKE N'%xp_cmdshell%'
                                      OR [js].[command] LIKE N'%sp_OACreate%' ) ) )
                       /*match the built-in policy cleanup job on what it does, not just on its name, so it cannot be used as a disguise*/
                       AND NOT ( [j].[name] = N'syspolicy_purge_history'
                                 AND [js].[subsystem] = N'PowerShell'
                                 AND [js].[command] LIKE N'%EraseSystemHealthPhantomRecords%'
                                 AND [js].[command] NOT LIKE N'%xp_cmdshell%'
                                 AND [js].[command] NOT LIKE N'%Start-Process%'
                                 AND [js].[command] NOT LIKE N'%Invoke-Expression%' );
            END TRY
            BEGIN CATCH
                SELECT @error_message = ERROR_MESSAGE(),
                       @error_number = ERROR_NUMBER();

                INSERT INTO #Results
                            ([CheckID],
                             [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation])
                VALUES      (506,
                             50,
                             CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Remote Code Execution' ELSE 'Check Failed' END,
                             N'SQL Server Agent job executing OS commands'
                             + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                             N'msdb',
                             @error_message,
                             N'Review the error message for details on what went wrong.');
            END CATCH;
        END;

      /*SQL Server service account is a member of the sysadmin role (virtual/built-in accounts are expected to be, so they are excluded)*/
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      SELECT 505                                                                                                                                                  AS [CheckID],
             2                                                                                                                                                    AS [Priority],
             'Excessive Privileges'                                                                                                                               AS [Findings Group],
             N'SQL Server service account in sysadmin'                                                                                                            AS [Finding],
             N'The SQL Server service account "' + @sql_svc_account
             + N'" being a sysadmin creates a privilege escalation path.'
             + @crlf
             + N'If an attacker gains access to the service account (or can run code as it, e.g. via xp_cmdshell) they''ll be able to connect to the instance with full sysadmin permissions.' AS [Details],
             N'Remove the service account from the sysadmin role. The database engine does not need its own service account to be a sysadmin.'                   AS [Recommendation],
             N'https://vladdba.com/SQLServerSvcAccount'                                                                                                           AS [URL]
      WHERE  @sql_svc_account IS NOT NULL
             AND @sql_svc_is_localsystem = 0
             AND @sql_svc_account NOT LIKE N'NT SERVICE\%'
             AND @sql_svc_account NOT LIKE N'NT AUTHORITY\%'
             AND IS_SRVROLEMEMBER(N'sysadmin', @sql_svc_account) = 1;
  END; /*Windows */
/*sa state*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 201,
       CASE
         WHEN [name] = N'sa' THEN 1
         ELSE 2
       END,
       CASE
         WHEN [name] = N'sa' THEN 'Excessive Privileges'
         ELSE 'Insufficient Hardening'
       END,
       CASE
         WHEN [name] = N'sa' THEN N'sa login is enabled'
         ELSE N'sa login is enabled and renamed'
       END,
       CASE
         WHEN [name] = N'sa' THEN N'The sa login is a well-known target for brute-force attacks because its name is predictable and it is always a member of the sysadmin role.'
                                  + @crlf
                                  + N'An attacker with sa access can do anything on the instance, including reading all data, dropping databases, or executing OS commands via xp_cmdshell.'
         ELSE N'The sa login (currently named ' + QUOTENAME([name]) + N') is identified by its fixed SID (0x01), not its name.'
              + @crlf
              + N'While renaming it obscures it, any login can query sys.sql_logins and find the account by SID.'
       END,
       CASE
         WHEN [name] = N'sa' THEN N'Disable it so it can no longer be used as a login for connections. '
         ELSE N'The more meaningful protection is disabling the account entirely. '
       END
       + @crlf
       + N'It can still be used internally as a database owner, to own and execute jobs, etc.',
       NULL
FROM   sys.[sql_logins]
WHERE  [sid] = 0x01
       AND [is_disabled] = 0;

/*mixed mode authentication*/
IF ( SERVERPROPERTY('IsIntegratedSecurityOnly') = 0 )
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      SELECT 102,
             3,
             'Attack Surface',
             N'Mixed mode authentication enabled',
             N'The instance accepts both Windows and SQL Server authentication. There are currently '
             + CAST(COUNT(1) AS NVARCHAR(10))
             + N' enabled SQL Server logins (excluding sa and system logins).'
             + @crlf
             + N'SQL Server logins rely on passwords stored in SQL Server and are the primary target of brute-force attacks, as they are not subject to Windows account lockout policies.',
             CASE
               WHEN COUNT(1) = 0 THEN N'No SQL Server logins other than sa are in use, so consider switching the instance to Windows authentication mode only.'
               ELSE N'If SQL Server logins are required, make sure they all have strong passwords with CHECK_POLICY enabled.'
                    + @crlf
                    + N'Otherwise, consider switching the instance to Windows authentication mode only.'
             END,
             N'https://learn.microsoft.com/en-us/sql/relational-databases/security/choose-an-authentication-mode'
      FROM   sys.[sql_logins]
      WHERE  [is_disabled] = 0
             AND [sid] <> 0x01
             AND [name] NOT LIKE N'##%';
  END;

/*fixed server role members*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 202                                      AS [CheckID],
       CASE
         WHEN [r].[name] IN ( N'sysadmin', N'securityadmin' ) THEN 1
         ELSE 2
       END                                      AS [Priority],
       'Excessive Privileges'                   AS [Findings Group],
       [r].[name] + N' role member'             AS [Finding],
       QUOTENAME([m].[name])
       + N' is a member of the ' + [r].[name]
       + N' fixed server role.' + @crlf
       + CASE [r].[name]
           WHEN N'sysadmin' THEN N'Members of the sysadmin fixed server role have unrestricted access to every object and operation on the instance.'
                                 + @crlf
                                 + N'There is no action they cannot perform, including dropping databases, modifying permissions, reading all data,'
                                 + @crlf
                                 + N'or executing OS-level commands through xp_cmdshell. The membership list should be kept as short as possible.'
           WHEN N'securityadmin' THEN N'Members of the securityadmin fixed server role manage logins and their properties.'
                                      + @crlf
                                      + N'They can GRANT, DENY, and REVOKE server-level permissions, they can also GRANT, DENY, and REVOKE database-level permissions if they have access to a database.'
                                      + @crlf
                                      + N'Additionally, securityadmin can reset passwords for SQL Server logins.'
                                      + @crlf
                                      + N'An attacker who compromises a securityadmin account can trivially escalate to full control of the instance.'
           WHEN N'dbcreator' THEN N'Besides creating databases, members of the dbcreator fixed server role can alter, drop, and restore any database, including ones they do not own.'
                                  + @crlf
                                  + N'While this role doesn''t have as many privileges as sysadmin, it still represents a significant risk if misused or compromised.'
           WHEN N'serveradmin' THEN N'Members of the serveradmin fixed server role can change server-wide configuration options and shut down the instance.'
                                    + @crlf
                                    + N'While this role doesn''t have as many privileges as sysadmin, it still represents a significant risk if misused or compromised.'
           WHEN N'##MS_DatabaseManager##' THEN N'Besides creating databases, members of the ##MS_DatabaseManager## fixed server role can alter any database, including ones they do not own.'
                                               + @crlf
                                               + N'Additionally, members of this role can potentially elevate their privileges under certain conditions.'
           WHEN N'processadmin' THEN N'Members of the processadmin fixed server role can end processes (sessions) running on the instance.'
                                     + @crlf
                                     + N'This can be used to disrupt applications, or to terminate sessions that are collecting audit or security related information.'
           WHEN N'setupadmin' THEN N'Members of the setupadmin fixed server role can add and remove linked servers.'
                                   + @crlf
                                   + N'A rogue or modified linked server can be used to reach other servers, or to run code via the security context configured for it.'
           WHEN N'bulkadmin' THEN N'Members of the bulkadmin fixed server role can run BULK INSERT.'
                                  + @crlf
                                  + N'This allows reading any file that the SQL Server service account has access to, and importing its contents into a table.'
           WHEN N'diskadmin' THEN N'Members of the diskadmin fixed server role can manage disk files.'
                                  + @crlf
                                  + N'While this role is rarely needed, it still represents a risk if misused or compromised.'
           WHEN N'##MS_LoginManager##' THEN N'Members of the ##MS_LoginManager## fixed server role can create, alter, and drop logins, including resetting passwords for SQL Server logins.'
                                            + @crlf
                                            + N'An attacker who compromises a member of this role can create new logins or take over existing non-privileged ones, which are potential stepping stones to elevated access.'
           WHEN N'##MS_SecurityDefinitionReader##' THEN N'Members of the ##MS_SecurityDefinitionReader## fixed server role can view the definition of all security related objects on the instance.'
                                                        + @crlf
                                                        + N'While this is a read-only role, it reveals which principals exist, their permissions, and role memberships, which helps an attacker identify privilege escalation paths.'
           WHEN N'##MS_ServerSecurityStateReader##' THEN N'Members of the ##MS_ServerSecurityStateReader## fixed server role can view server security state information through DMVs.'
                                                         + @crlf
                                                         + N'While this is a read-only role, it exposes security related runtime information, such as server audit status.'
         END
       + CASE
           WHEN [m].[type] = 'R' THEN @crlf + N'Note: ' + QUOTENAME([m].[name])
                                      + N' is a user-defined server role, so all of its members inherit these privileges.'
           ELSE N''
         END                                    AS [Details],
       N'Review if ' + QUOTENAME([m].[name])
       + N' actually needs ' + [r].[name]
       + N' level privileges.'
       + CASE
           WHEN [r].[name] = N'securityadmin'
                AND @version >= 16 THEN @crlf + N'Consider using the new fixed server role ##MS_LoginManager##.'
           ELSE N''
         END                                    AS [Recommendation],
       CASE
         WHEN [r].[name] = N'securityadmin' THEN N'https://vladdba.com/PrivEscPermissions'
         WHEN [r].[name] LIKE N'##MS[_]%' THEN N'https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles-introduced-in-sql-server-2022'
         ELSE N'https://learn.microsoft.com/en-us/sql/relational-databases/security/authentication-access/server-level-roles?view=sql-server-ver17#fixed-server-level-roles'
       END                                      AS [URL]
FROM   sys.[server_role_members] AS [rm]
       INNER JOIN sys.[server_principals] AS [r]
               ON [rm].[role_principal_id] = [r].[principal_id]
       INNER JOIN sys.[server_principals] AS [m]
               ON [rm].[member_principal_id] = [m].[principal_id]
WHERE  [r].[name] IN ( N'sysadmin', N'securityadmin', N'dbcreator', N'serveradmin', N'processadmin',
                       N'setupadmin', N'bulkadmin', N'diskadmin', N'##MS_DatabaseManager##', N'##MS_LoginManager##',
                       N'##MS_SecurityDefinitionReader##', N'##MS_ServerSecurityStateReader##' )
       /*E and X are Microsoft Entra logins and groups*/
       AND [m].[type] IN ( 'S', 'U', 'G', 'R', 'E', 'X' )
       AND [m].[is_disabled] = 0
       AND [m].[sid] <> 0x01
       AND [m].[name] NOT LIKE N'NT SERVICE\%'
       AND [m].[name] <> N'l_certSignSmDetach'
       /*skip logins that are denied CONNECT SQL, the equivalent of denylogin in the old syslogins view*/
       AND NOT EXISTS (SELECT 1
                       FROM   sys.[server_permissions] AS [sp]
                       WHERE  [sp].[grantee_principal_id] = [m].[principal_id]
                              AND [sp].[class] = 100
                              AND [sp].[type] = 'COSQ'
                              AND [sp].[state] = 'D')
ORDER  BY CASE [r].[name]
            WHEN N'sysadmin' THEN 1
            WHEN N'securityadmin' THEN 2
            WHEN N'dbcreator' THEN 3
            WHEN N'serveradmin' THEN 4
            ELSE 5
          END,
          [m].[name];

/*CONTROL SERVER permission*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 203,
       1,
       'Privilege Escalation Path',
       N'Login with CONTROL SERVER permission',
       QUOTENAME([pri].[name])
       + N' has CONTROL SERVER permission, which is almost as powerful as being a sysadmin role member.'
       + @crlf
       + N'With CONTROL SERVER, a login can impersonate any other login, including sysadmins, effectively giving them full control over the instance.',
       N'Review if ' + QUOTENAME([pri].name)
       + N' really needs CONTROL SERVER level privileges. If not, revoke the permission.',
       N'https://vladdba.com/PrivEscPermissions'
FROM   sys.[server_principals] AS [pri]
       INNER JOIN sys.[server_permissions] AS [perm]
               ON [perm].[grantee_principal_id] = [pri].[principal_id]
WHERE  [perm].[state] IN ( 'G', 'W' )
       AND [perm].[class] = 100
       AND [perm].[type] = 'CL'
       AND [pri].[type] IN ( 'R', 'S', 'U', 'G' );

/*IMPERSONATE ANY LOGIN*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 204,
       1,
       'Privilege Escalation Path',
       N'Login with IMPERSONATE ANY LOGIN permission',
       QUOTENAME([pri].[name])
       + N' has IMPERSONATE ANY LOGIN permission, which allows them to impersonate any login on the instance.'
       + @crlf
       + N'This permission allows them to effectively escalate their privileges to those of any other login, including sysadmins, by impersonating them.',
       N'Review if ' + QUOTENAME([pri].name)
       + N' really needs IMPERSONATE ANY LOGIN level privileges. If not, revoke the permission.',
       N'https://vladdba.com/PrivEscPermissions'
FROM   sys.[server_principals] AS [pri]
       INNER JOIN sys.[server_permissions] AS [perm]
               ON [perm].[grantee_principal_id] = [pri].[principal_id]
WHERE  [perm].[state] IN ( 'G', 'W' )
       AND [perm].[class] = 100
       AND [perm].[type] = 'IAL'
       AND [pri].[type] IN ( 'R', 'S', 'U', 'G' );

/*IMPERSONATE / CONTROL on privileged logins */
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 205,
       1,
       'Privilege Escalation Path',
       N'Login with IMPERSONATE permission on privileged logins',
       QUOTENAME([pri].[name])
       + CASE
           WHEN [perm].[type] = 'CL' THEN N' has CONTROL permission (which includes IMPERSONATE) on '
           ELSE N' has IMPERSONATE permission on '
         END
       + QUOTENAME([target].[name]) + N', which '
       + [tp].[reason] + N'.' + @crlf
       + N'This allows ' + QUOTENAME([pri].[name])
       + N' to execute code with the privileges of ' + QUOTENAME([target].[name]) + N'.'
       + @crlf
       + N'Additionally, on instances that do not have the December 2026 security patch, anyone with the ALTER ANY LOGIN permission can reset the password of '
       + QUOTENAME([pri].[name])
       + N' and use it to escalate their privileges to those of ' + QUOTENAME([target].[name]) + N'.',
       N'Review if ' + QUOTENAME([pri].[name])
       + N' really needs to impersonate '
       + QUOTENAME([target].[name]) + N'.' + @crlf
       + N'If not, revoke the permission.',
       N'https://vladdba.com/PrivEscPermissions'
FROM   sys.[server_principals] AS [pri]
       INNER JOIN sys.[server_permissions] AS [perm]
               ON [perm].[grantee_principal_id] = [pri].[principal_id]
       INNER JOIN sys.[server_principals] AS [target]
               ON [perm].[major_id] = [target].[principal_id]
       CROSS APPLY (SELECT CASE
                             WHEN [target].[sid] = 0x01 THEN N'is the sa login'
                             WHEN EXISTS (SELECT 1
                                          FROM   sys.[server_role_members] AS [rm]
                                                 INNER JOIN sys.[server_principals] AS [r]
                                                         ON [rm].[role_principal_id] = [r].[principal_id]
                                          WHERE  [rm].[member_principal_id] = [target].[principal_id]
                                                 AND [r].[name] = N'sysadmin') THEN N'is a member of the sysadmin role'
                             WHEN EXISTS (SELECT 1
                                          FROM   sys.[server_permissions] AS [tperm]
                                          WHERE  [tperm].[grantee_principal_id] = [target].[principal_id]
                                                 AND [tperm].[class] = 100
                                                 AND [tperm].[type] = 'CL'
                                                 AND [tperm].[state] IN ( 'G', 'W' )) THEN N'has the CONTROL SERVER permission'
                             WHEN EXISTS (SELECT 1
                                          FROM   sys.[server_permissions] AS [tperm]
                                          WHERE  [tperm].[grantee_principal_id] = [target].[principal_id]
                                                 AND [tperm].[class] = 100
                                                 AND [tperm].[type] = 'IAL'
                                                 AND [tperm].[state] IN ( 'G', 'W' )) THEN N'has the IMPERSONATE ANY LOGIN permission'
                             WHEN EXISTS (SELECT 1
                                          FROM   sys.[server_role_members] AS [rm]
                                                 INNER JOIN sys.[server_principals] AS [r]
                                                         ON [rm].[role_principal_id] = [r].[principal_id]
                                          WHERE  [rm].[member_principal_id] = [target].[principal_id]
                                                 AND [r].[name] = N'securityadmin') THEN N'is a member of the securityadmin role'
                           END AS [reason]) AS [tp]
WHERE  [perm].[state] IN ( 'G', 'W' )
       AND [perm].[class] = 101
       AND [perm].[type] IN ( 'IM', 'CL' )
       AND [pri].[type] IN ( 'R', 'S', 'U', 'G' )
       AND [tp].[reason] IS NOT NULL;

/*ALTER SETTINGS permission*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 206, 2, 'Excessive Privileges', N'Login with ALTER SETTINGS permission', QUOTENAME([pri].[name])
       + N' has ALTER SETTINGS permission, which allows them to change server-level settings.'
       + @crlf
       + N'This permission can be used to modify the configuration of the SQL Server instance.',
       N'Review if ' + QUOTENAME([pri].name)
       + N' really needs ALTER SETTINGS level privileges. If not, revoke the permission.',
       NULL
FROM   sys.[server_principals] AS [pri]
       INNER JOIN sys.[server_permissions] AS [perm]
               ON [perm].[grantee_principal_id] = [pri].[principal_id]
WHERE  [perm].[state] IN ( 'G', 'W' )
       AND [perm].[class] = 100
       AND [perm].[type] = 'ALST'
       AND [pri].[type] IN ( 'R', 'S', 'U', 'G' );

/*other powerful server level permissions granted directly to logins and server roles*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 212,
       CASE
         WHEN [perm].[permission_name] IN ( N'ALTER ANY LOGIN', N'ALTER ANY SERVER ROLE', N'UNSAFE ASSEMBLY' ) THEN 1
         ELSE 2
       END,
       'Excessive Privileges',
       N'Login with ' + [perm].[permission_name] + N' permission',
       QUOTENAME([pri].[name])
       + N' has the ' + [perm].[permission_name] + N' permission'
       + CASE
           WHEN [perm].[state] = 'W' THEN N' (WITH GRANT OPTION)'
           ELSE N''
         END
       + N'.' + @crlf
       + CASE [perm].[permission_name]
           WHEN N'ALTER ANY LOGIN' THEN N'This permission allows creating, altering, and dropping logins, changing their passwords, and enabling or disabling them.'
                                        + @crlf
                                        + N'It can be used to take over non-privileged logins or to create new ones, and its impact is similar to the securityadmin role.'
                                        + @crlf
                                        + N'Additionally, on instances that do not have the December 2026 security patch, this permission can be abused for privilege escalation'
                                        + @crlf
                                        + N'if there are logins that can impersonate high-privileged logins (see the "Login with IMPERSONATE permission on privileged logins" finding).'
           WHEN N'ALTER ANY SERVER ROLE' THEN N'This permission allows creating, altering, and dropping user-defined server roles and managing their membership.'
                                              + @crlf
                                              + N'If any user-defined server role holds powerful permissions, this becomes a privilege escalation path.'
           WHEN N'UNSAFE ASSEMBLY' THEN N'This permission allows registering assemblies with the UNSAFE permission set, which can run unmanaged code with the privileges of the SQL Server service account.'
           WHEN N'EXTERNAL ACCESS ASSEMBLY' THEN N'This permission allows registering assemblies that can access resources outside SQL Server, such as the file system, registry and network.'
           WHEN N'ALTER ANY CREDENTIAL' THEN N'This permission allows creating and modifying credentials, which store authentication information used to access resources outside SQL Server (and by Agent proxies).'
           WHEN N'ALTER ANY LINKED SERVER' THEN N'This permission allows creating and modifying linked servers, which can be used to reach other servers using a stored security context.'
           WHEN N'ALTER ANY ENDPOINT' THEN N'This permission allows creating and modifying endpoints, which control how and where the instance accepts connections.'
           WHEN N'ALTER ANY DATABASE' THEN N'This permission allows creating, altering, attaching, and restoring any database on the instance.'
           WHEN N'ALTER ANY SERVER AUDIT' THEN N'This permission allows creating, altering, and dropping server audits and audit specifications, which makes it possible to tamper with the audit trail.'
           WHEN N'ALTER ANY EVENT SESSION' THEN N'This permission allows creating, altering, and dropping Extended Events sessions, which can be used to tamper with monitoring or to collect sensitive information like query text.'
           WHEN N'ADMINISTER BULK OPERATIONS' THEN N'This permission allows running BULK INSERT, which can read any file that the SQL Server service account has access to.'
           WHEN N'ALTER TRACE' THEN N'This permission allows creating and running traces, which can capture sensitive information like query text and parameter values.'
           WHEN N'SHUTDOWN' THEN N'This permission allows shutting down the instance.'
           WHEN N'CONNECT ANY DATABASE' THEN N'This permission allows connecting to every existing and future database on the instance without requiring a mapped database user.'
           WHEN N'SELECT ALL USER SECURABLES' THEN N'This permission allows reading all data in every database the principal can connect to, bypassing object level permissions.'
         END,
       N'Review if ' + QUOTENAME([pri].[name])
       + N' really needs the ' + [perm].[permission_name]
       + N' permission. If not, revoke it.',
       CASE
         WHEN [perm].[permission_name] = N'ALTER ANY LOGIN' THEN N'https://vladdba.com/CVE-2026-66823'
         ELSE NULL
       END
FROM   sys.[server_principals] AS [pri]
       INNER JOIN sys.[server_permissions] AS [perm]
               ON [perm].[grantee_principal_id] = [pri].[principal_id]
WHERE  [perm].[state] IN ( 'G', 'W' )
       AND [perm].[class] = 100
       AND [perm].[permission_name] IN ( N'ALTER ANY LOGIN', N'ALTER ANY SERVER ROLE', N'UNSAFE ASSEMBLY', N'EXTERNAL ACCESS ASSEMBLY',
                                         N'ALTER ANY CREDENTIAL', N'ALTER ANY LINKED SERVER', N'ALTER ANY ENDPOINT', N'ALTER ANY DATABASE',
                                         N'ALTER ANY SERVER AUDIT', N'ALTER ANY EVENT SESSION', N'ADMINISTER BULK OPERATIONS', N'ALTER TRACE',
                                         N'SHUTDOWN', N'CONNECT ANY DATABASE', N'SELECT ALL USER SECURABLES' )
       AND [pri].[type] IN ( 'R', 'S', 'U', 'G', 'E', 'X' )
       AND ISNULL([pri].[is_disabled], 0) = 0
       AND [pri].[sid] <> 0x01
       /*sysadmin already has everything and permissions granted to public have their own findings*/
       AND [pri].[name] NOT IN ( N'public', N'sysadmin' )
       AND [pri].[name] NOT LIKE N'##%'
       AND [pri].[name] NOT LIKE N'NT SERVICE\%'
ORDER  BY [pri].[name],
          [perm].[permission_name];

/*Weak passwords*/
IF ( @can_view_password_hash = 1 )
  BEGIN
INSERT INTO #FoundPasswords
            ([LoginName],
             [FoundPassword],
             [PasswordSource])
SELECT [name],
       [name],
       'Password same as login name'
FROM   sys.[sql_logins]
WHERE  [is_disabled] = 0
       AND [name] NOT LIKE N'##%'
       AND PWDCOMPARE([name], [password_hash]) = 1;

INSERT INTO #FoundPasswords
            ([LoginName],
             [FoundPassword],
             [PasswordSource])
SELECT [l].[name],
       [c].[Candidates],
       [c].[CandidateSource]
FROM   sys.[sql_logins] AS [l]
       INNER JOIN #PassCandidates AS [c]
               ON PWDCOMPARE([c].[Candidates], [l].[password_hash]) = 1
WHERE  [l].[is_disabled] = 0
       AND [l].[name] NOT LIKE N'##%'
       AND NOT EXISTS (SELECT 1
                       FROM   #FoundPasswords
                       WHERE  [LoginName] = [l].[name]);

/*the actual password is intentionally not included in the output so that the report doesn't become a credential store*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 210                  AS [CheckID],
       1                AS [Priority],
       'Weak Passwords' AS [Findings Group],
       [fp].[PasswordSource] AS [Finding],
       N'Login ' + QUOTENAME([fp].[LoginName])
       + CASE [fp].[PasswordSource]
           WHEN 'Blank password' THEN N' has a blank password.'
           WHEN 'Password same as login name' THEN N' has a password that is identical to its login name.'
           ELSE N' uses a password that is on the list of most common passwords.'
         END
       + CASE
           WHEN [l].[sid] = 0x01 THEN @crlf + N'This is the sa login, so anyone guessing this password gets full sysadmin access to the instance.'
           WHEN IS_SRVROLEMEMBER(N'sysadmin', [fp].[LoginName]) = 1 THEN @crlf + N'This login is a member of the sysadmin role, so anyone guessing this password gets full sysadmin access to the instance.'
           ELSE N''
         END,
       N'Change the password to a strong, unique one that is not based on common words or patterns, and enable CHECK_POLICY for the login.',
       NULL
FROM   #FoundPasswords AS [fp]
       INNER JOIN sys.[sql_logins] AS [l]
               ON [l].[name] = [fp].[LoginName];
  END;
ELSE
  BEGIN
      INSERT INTO #Results
                  ([CheckID], [Priority], [Findings Group], [Finding], [Details], [Recommendation])
      VALUES      (210, 50, 'Weak Passwords', N'Weak password detection - skipped',
                   N'Check skipped because the login cannot view password hashes.',
                   CASE
                     WHEN @version >= 16 THEN N'Grant VIEW ANY CRYPTOGRAPHICALLY SECURED DEFINITION or run the checks as sysadmin.'
                     ELSE N'Grant CONTROL SERVER or run the checks as sysadmin.'
                   END);
  END;

/*logins not subject to the password policy*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 211,
       CASE
         WHEN [l].[sid] = 0x01
               OR IS_SRVROLEMEMBER(N'sysadmin', [l].[name]) = 1 THEN 1
         ELSE 2
       END              AS [Priority],
       'Weak Passwords' AS [Findings Group],
       CASE
         WHEN [l].[sid] = 0x01
               OR IS_SRVROLEMEMBER(N'sysadmin', [l].[name]) = 1 THEN N'sysadmin login with CHECK_POLICY off'
         ELSE N'Login with CHECK_POLICY off'
       END              AS [Finding],
       N'Login ' + QUOTENAME([l].[name])
       + N' was created or altered with CHECK_POLICY = OFF, so its password was never validated against the Windows password policy'
       + @crlf
       + N'and could be short, trivial or identical to the login name without anyone noticing.'
       + CASE
           WHEN [l].[sid] = 0x01 THEN @crlf + N'This is the sa login, so a weak password here hands out full sysadmin access.'
           WHEN IS_SRVROLEMEMBER(N'sysadmin', [l].[name]) = 1 THEN @crlf + N'This login is a member of the sysadmin role, so a weak password here hands out full sysadmin access.'
           ELSE N''
         END,
       N'Update the login with a strong password and CHECK_POLICY = ON to ensure that the password is compliant with the password policy.',
       NULL
FROM   sys.[sql_logins] AS [l]
WHERE  [l].[is_disabled] = 0
       AND [l].[name] NOT LIKE N'##%'
       AND NOT EXISTS (SELECT 1
                       FROM   #FoundPasswords
                       WHERE  [LoginName] = [l].[name])
       AND [l].[is_policy_checked] = 0;

/*No audit for failed logins*/
DECLARE @audit_level      INT = NULL,
        @audit_level_read BIT = 0;

BEGIN TRY
    EXEC master.dbo.xp_instance_regread
      @rootkey    = 'HKEY_LOCAL_MACHINE',
      @key        = 'SOFTWARE\Microsoft\MSSQLServer\MSSQLServer',
      @value_name = 'AuditLevel',
      @value      = @audit_level OUTPUT,
      @no_output  = 'no_output';

    SET @audit_level_read = 1;
END TRY
BEGIN CATCH
    SELECT @audit_level_read = 0,
           @error_message = ERROR_MESSAGE(),
           @error_number = ERROR_NUMBER();
END CATCH;

IF ( @audit_level_read = 1
     AND ISNULL(@audit_level, 0) < 2 )
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      VALUES      (301,1,'Insufficient Auditing','Failed login auditing not enabled',N'Failed login attempts are not being audited.'
                                                                                 + @crlf
                                                                                 + N'This means that if an attacker is trying to brute-force passwords, there will be no record of these attempts in the SQL Server logs.',N'Enable auditing of failed login attempts to ensure that you have visibility into potential unauthorized access attempts.',NULL);
  END;

IF ( @audit_level_read = 0
     AND @error_number NOT IN ( 229, 297, 300, 916 ) )
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      VALUES      (301,50,'Check Failed','Could not read login auditing configuration',@error_message,N'Check the "Login auditing" setting in the instance properties (Security page) manually.',NULL);

      INSERT INTO #Results
                  ([CheckID], [Priority], [Findings Group], [Finding], [Details], [Recommendation])
      VALUES      (302, 50, 'Check Failed', N'Failed login attempts - failed',
                   N'The login auditing configuration could not be read: ' + @error_message,
                   N'Review the SQL Server error logs manually.');
  END;

IF ( @audit_level_read = 0
     AND @error_number IN ( 229, 297, 300, 916 ) )
  BEGIN
      INSERT INTO #Results
                  ([CheckID], [Priority], [Findings Group], [Finding], [Details], [Recommendation])
      VALUES      (301, 50, 'Insufficient Auditing', N'Failed login auditing not enabled - skipped',
                   N'Could not read the login auditing configuration: ' + @error_message,
                   N'Run the checks as sysadmin or review the login auditing configuration manually.'),
                  (302, 50, 'Failed Login Attempts', N'Failed login attempts - skipped',
                   N'Check skipped because the login auditing configuration could not be read.',
                   N'Run the checks as sysadmin or review the SQL Server error logs manually.');
  END;

/*Failed logins in the current and previous log*/
IF ( @audit_level >= 2 )
  BEGIN
      IF OBJECT_ID('tempdb..#FailedLogins') IS NOT NULL
        BEGIN
            DROP TABLE #FailedLogins;
        END;

      CREATE TABLE #FailedLogins
        (
           [LogDate]     DATETIME,
           [ProcessInfo] NVARCHAR(50),
           [Text]        NVARCHAR(4000)
        );

      /*previous log - might not exist on a freshly installed instance*/
      BEGIN TRY
          INSERT #FailedLogins
          EXEC sp_readerrorlog
            1,
            1,
            N'Login failed';
      END TRY
      BEGIN CATCH
          SELECT @error_message = ERROR_MESSAGE(),
                 @error_number = ERROR_NUMBER();

          IF ( @error_number IN ( 229, 297, 300, 916 ) )
            BEGIN
                INSERT INTO #Results
                            ([CheckID], [Priority], [Findings Group], [Finding], [Details], [Recommendation])
                VALUES      (302, 50, 'Failed Login Attempts', N'Failed login attempts in previous error log - skipped',
                             @error_message, N'Grant permission to read the error log or run the checks as sysadmin.');
            END;
      END CATCH;

      /*current log*/
      BEGIN TRY
          INSERT #FailedLogins
          EXEC sp_readerrorlog
            0,
            1,
            N'Login failed';
      END TRY
      BEGIN CATCH
          SELECT @error_message = ERROR_MESSAGE(),
                 @error_number = ERROR_NUMBER();

          INSERT INTO #Results
                      ([CheckID],
                       [Priority],
                       [Findings Group],
                       [Finding],
                       [Details],
                       [Recommendation])
          VALUES      (302,
                       50,
                       CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Failed Login Attempts' ELSE 'Check Failed' END,
                       N'Failed login attempts' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                       @error_message,
                       N'Review the error message for details on what went wrong.');
      END CATCH;

      IF ( @engine_edition = 8 )
        BEGIN
            DELETE FROM #FailedLogins
            WHERE  [Text] LIKE N'Login failed for user ''AzureSQLConnectivityChecker''%';
        END;

      DECLARE @failed_login_counts BIGINT,
              @min_date            DATETIME,
              @max_date            DATETIME;

      SELECT @failed_login_counts = COUNT(1),
             @min_date = MIN([LogDate]),
             @max_date = MAX([LogDate])
      FROM   #FailedLogins;

      IF @failed_login_counts > 0
        BEGIN
            INSERT INTO #Results
                        ([CheckID],
                         [Priority],
                         [Findings Group],
                         [Finding],
                         [Details],
                         [Recommendation],
                         [URL])
            SELECT 302,
                   CASE
                     WHEN @failed_login_counts < 10 THEN 2
                     ELSE 1
                   END                               AS [Priority],
                   'Failed Login Attempts'           AS [Findings Group],
                   N'Failed login attempts detected' AS [Finding],
                   CAST(@failed_login_counts AS NVARCHAR(20))
                   + N' failed login attempts were detected in the SQL Server error logs between '
                   + CONVERT(VARCHAR(25), @min_date, 120)
                   + N' and '
                   + CONVERT(VARCHAR(25), @max_date, 120) + N'.'
                   + @crlf
                   + N'Repeated attempts from the same login and client address are listed as separate findings.',
                   N'Review the failed login attempts to identify any potential unauthorized access attempts.'
                   + @crlf
                   + N'If you see a high number of failed logins, consider implementing additional security measures such as account lockout.',
                   NULL;

            /*group by login name and client address so that brute-force attempts and attempts against sa stand out*/
            INSERT INTO #Results
                        ([CheckID],
                         [Priority],
                         [Findings Group],
                         [Finding],
                         [Details],
                         [Recommendation],
                         [URL])
            SELECT TOP (20) 302                       AS [CheckID],
                            CASE
                              WHEN [g].[LoginName] = N'sa'
                                    OR [g].[Attempts] >= 100 THEN 1
                              ELSE 2
                            END                       AS [Priority],
                            'Failed Login Attempts'   AS [Findings Group],
                            CASE
                              WHEN [g].[LoginName] = N'sa' THEN N'Failed login attempts targeting sa'
                              ELSE N'Repeated failed login attempts'
                            END                       AS [Finding],
                            CAST([g].[Attempts] AS NVARCHAR(20))
                            + N' failed login attempts for login '
                            + QUOTENAME([g].[LoginName])
                            + N' from client address '
                            + [g].[ClientAddress]
                            + N' between '
                            + CONVERT(VARCHAR(25), [g].[FirstAttempt], 120)
                            + N' and '
                            + CONVERT(VARCHAR(25), [g].[LastAttempt], 120)
                            + N'.'
                            + CASE
                                WHEN [g].[LoginName] = N'sa' THEN @crlf
                                                                  + N'The sa login is the most common brute-force target since it''s guaranteed to exist and to be a sysadmin.'
                                ELSE N''
                              END                     AS [Details],
                            N'Determine if the source is a misconfigured application or an actual attack and act accordingly'
                            + @crlf
                            + N'(firewall rules, disabling the targeted login, changing its password, enabling account lockout policies).' AS [Recommendation],
                            NULL                      AS [URL]
            FROM   (SELECT [p].[LoginName],
                           [p].[ClientAddress],
                           COUNT(1)     AS [Attempts],
                           MIN([LogDate]) AS [FirstAttempt],
                           MAX([LogDate]) AS [LastAttempt]
                    FROM   #FailedLogins AS [fl]
                           CROSS APPLY (SELECT CHARINDEX(N'[CLIENT: ', [fl].[Text]) AS [ClientStart]) AS [cs]
                           CROSS APPLY (SELECT CASE
                                                 WHEN [cs].[ClientStart] > 0 THEN CHARINDEX(N']', [fl].[Text], [cs].[ClientStart])
                                                 ELSE 0
                                               END AS [ClientEnd]) AS [ce]
                           CROSS APPLY (SELECT CASE
                                                 WHEN [fl].[Text] LIKE N'Login failed for user ''%''%' THEN SUBSTRING([fl].[Text], 24, CHARINDEX(N'''', [fl].[Text], 24) - 24)
                                                 ELSE N'<unknown>'
                                               END AS [LoginName],
                                               CASE
                                                 WHEN [cs].[ClientStart] > 0
                                                      AND [ce].[ClientEnd] > [cs].[ClientStart] + 9 THEN SUBSTRING([fl].[Text], [cs].[ClientStart] + 9, [ce].[ClientEnd] - [cs].[ClientStart] - 9)
                                                 ELSE N'<unknown>'
                                               END AS [ClientAddress]) AS [p]
                    GROUP  BY [p].[LoginName],
                              [p].[ClientAddress]) AS [g]
            WHERE  [g].[LoginName] = N'sa'
                    OR [g].[Attempts] >= 10
            ORDER  BY [g].[Attempts] DESC;
        END;

      DROP TABLE #FailedLogins;
  END;

/*error logs count*/
DECLARE @error_log_count    INT,
        @error_log_count_ok BIT = 0;

BEGIN TRY
    EXEC master.dbo.xp_instance_regread
      @rootkey    = N'HKEY_LOCAL_MACHINE',
      @key        = N'Software\Microsoft\MSSQLServer\MSSQLServer',
      @value_name = N'NumErrorLogs',
      @value      = @error_log_count OUTPUT,
      @no_output  = 'no_output';

    SET @error_log_count_ok = 1;
END TRY
BEGIN CATCH
    SELECT @error_log_count_ok = 0,
           @error_message = ERROR_MESSAGE(),
           @error_number = ERROR_NUMBER();
END CATCH;

IF ( @error_log_count_ok = 0 )
  BEGIN
      INSERT INTO #Results
                  ([CheckID], [Priority], [Findings Group], [Finding], [Details], [Recommendation])
      VALUES      (303, 50,
                   CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Insufficient Auditing' ELSE 'Check Failed' END,
                   N'Limited number of error logs retained' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                   N'Could not read the error log retention configuration: ' + @error_message,
                   N'Review the error log retention configuration manually or run the checks as sysadmin.');
  END;

/*the registry value is absent when the default of 6 is in use*/
IF ( @error_log_count_ok = 1
     AND ISNULL(@error_log_count, 6) < 20 )
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation])
      SELECT 303,
             2,
             'Insufficient Auditing',
             N'Limited number of error logs retained',
             N'The instance is configured to retain only '
             + CAST(ISNULL(@error_log_count, 6) AS NVARCHAR(10))
             + N' error logs.' + @crlf
             + N'This limits your ability to review historical failed login attempts and other important events that may be relevant for security investigations.',
             N'Configure the instance to retain a minimum of 20 error logs to allow for effective security monitoring and investigations.';
  END;

/*server audit coverage*/
DECLARE @audit_groups TABLE
  (
     [ActionName] NVARCHAR(128) NOT NULL PRIMARY KEY
  );
DECLARE @audit_config TABLE
  (
     [AuditID]      INT,
     [ActionName]   NVARCHAR(128),
     [AuditEnabled] BIT,
     [SpecEnabled]  BIT,
     [HasFilter]    BIT
  );
DECLARE @audit_runtime TABLE
  (
     [AuditID]    INT,
     [StatusDesc] NVARCHAR(60)
  );
DECLARE @audit_status TABLE
  (
     [ActionName]     NVARCHAR(128),
     [CoverageStatus] VARCHAR(10)
  );
DECLARE @audit_runtime_read     BIT = 0,
        @audit_groups_configured INT,
        @missing_groups         NVARCHAR(MAX),
        @filtered_groups        NVARCHAR(MAX);

/*the audit catalog views look empty to callers that have neither ALTER ANY SERVER AUDIT nor VIEW ANY DEFINITION*/
IF ( @can_view_all_logins = 1
      OR HAS_PERMS_BY_NAME(NULL, NULL, 'ALTER ANY SERVER AUDIT') = 1 )
  BEGIN
      BEGIN TRY
          INSERT INTO @audit_groups
                      ([ActionName])
          VALUES      (N'AUDIT_CHANGE_GROUP'),
                      (N'DBCC_GROUP'),
                      (N'SERVER_OBJECT_CHANGE_GROUP'),
                      (N'SERVER_OBJECT_OWNERSHIP_CHANGE_GROUP'),
                      (N'SERVER_OBJECT_PERMISSION_CHANGE_GROUP'),
                      (N'SERVER_OPERATION_GROUP'),
                      (N'SERVER_PERMISSION_CHANGE_GROUP'),
                      (N'SERVER_PRINCIPAL_CHANGE_GROUP'),
                      (N'SERVER_PRINCIPAL_IMPERSONATION_GROUP'),
                      (N'SERVER_ROLE_MEMBER_CHANGE_GROUP'),
                      (N'SERVER_STATE_CHANGE_GROUP'),
                      (N'LOGIN_CHANGE_PASSWORD_GROUP'),
                      (N'FAILED_LOGIN_GROUP'),
                      (N'SUCCESSFUL_LOGIN_GROUP'),
                      (N'FAILED_DATABASE_AUTHENTICATION_GROUP'),
                      (N'DATABASE_CHANGE_GROUP'),
                      (N'DATABASE_OWNERSHIP_CHANGE_GROUP'),
                      (N'DATABASE_OBJECT_OWNERSHIP_CHANGE_GROUP'),
                      (N'DATABASE_OBJECT_PERMISSION_CHANGE_GROUP'),
                      (N'DATABASE_ROLE_MEMBER_CHANGE_GROUP'),
                      (N'DATABASE_PRINCIPAL_CHANGE_GROUP'),
                      (N'DATABASE_PRINCIPAL_IMPERSONATION_GROUP'),
                      (N'APPLICATION_ROLE_CHANGE_PASSWORD_GROUP');

          /*contained databases, and with them this audit action group, were introduced in SQL Server 2012*/
          IF ( @version < 11 )
            BEGIN
                DELETE FROM @audit_groups
                WHERE  [ActionName] = N'FAILED_DATABASE_AUTHENTICATION_GROUP';
            END;

          /*the predicate column of sys.server_audits was introduced in SQL Server 2012*/
          SET @sql = N'SELECT [sa].[audit_id], [sasd].[audit_action_name], [sa].[is_state_enabled], [sas].[is_state_enabled], '
                     + CASE
                         WHEN @version >= 11 THEN N'CASE WHEN NULLIF(LTRIM(RTRIM([sa].[predicate])), N'''') IS NULL THEN 0 ELSE 1 END'
                         ELSE N'0'
                       END
                     + @crlf + N'FROM sys.[server_audit_specifications] AS [sas]'
                     + @crlf + N'INNER JOIN sys.[server_audits] AS [sa] ON [sas].[audit_guid] = [sa].[audit_guid]'
                     + @crlf
                     + N'INNER JOIN sys.[server_audit_specification_details] AS [sasd] ON [sas].[server_specification_id] = [sasd].[server_specification_id]'
                     + @crlf + N'WHERE [sasd].[is_group] = 1;';

          INSERT INTO @audit_config
          EXEC sp_executesql
            @sql;

          /*the runtime state needs VIEW SERVER (SECURITY) STATE - without it enabled audits are assumed to be running*/
          BEGIN TRY
              INSERT INTO @audit_runtime
                          ([AuditID],
                           [StatusDesc])
              SELECT [audit_id],
                     [status_desc]
              FROM   sys.[dm_server_audit_status];

              SET @audit_runtime_read = 1;
          END TRY
          BEGIN CATCH
              SET @audit_runtime_read = 0;
          END CATCH;

          INSERT INTO @audit_status
                      ([ActionName],
                       [CoverageStatus])
          SELECT [g].[ActionName],
                 CASE
                   WHEN EXISTS (SELECT 1
                                FROM   @audit_config AS [c]
                                       LEFT JOIN @audit_runtime AS [rt]
                                              ON [c].[AuditID] = [rt].[AuditID]
                                WHERE  [c].[ActionName] = [g].[ActionName]
                                       AND [c].[AuditEnabled] = 1
                                       AND [c].[SpecEnabled] = 1
                                       AND [c].[HasFilter] = 0
                                       AND ( @audit_runtime_read = 0
                                              OR [rt].[StatusDesc] = N'STARTED' )) THEN 'Covered'
                   WHEN EXISTS (SELECT 1
                                FROM   @audit_config AS [c]
                                       LEFT JOIN @audit_runtime AS [rt]
                                              ON [c].[AuditID] = [rt].[AuditID]
                                WHERE  [c].[ActionName] = [g].[ActionName]
                                       AND [c].[AuditEnabled] = 1
                                       AND [c].[SpecEnabled] = 1
                                       AND [c].[HasFilter] = 1
                                       AND ( @audit_runtime_read = 0
                                              OR [rt].[StatusDesc] = N'STARTED' )) THEN 'Filtered'
                   ELSE 'Missing'
                 END
          FROM   @audit_groups AS [g];

          SELECT @audit_groups_configured = COUNT(1)
          FROM   @audit_status
          WHERE  [CoverageStatus] <> 'Missing';

          SELECT @missing_groups = STUFF((SELECT N', ' + [ActionName]
                                          FROM   @audit_status
                                          WHERE  [CoverageStatus] = 'Missing'
                                          ORDER  BY [ActionName]
                                          FOR XML PATH(N''), TYPE).value('.', 'NVARCHAR(MAX)'), 1, 2, N''),
                 @filtered_groups = STUFF((SELECT N', ' + [ActionName]
                                           FROM   @audit_status
                                           WHERE  [CoverageStatus] = 'Filtered'
                                           ORDER  BY [ActionName]
                                           FOR XML PATH(N''), TYPE).value('.', 'NVARCHAR(MAX)'), 1, 2, N'');

          IF ( @missing_groups IS NOT NULL
                OR @filtered_groups IS NOT NULL )
            BEGIN
                INSERT INTO #Results
                            ([CheckID],
                             [Priority],
                             [Findings Group],
                             [Finding],
                             [Details],
                             [Recommendation],
                             [URL])
                VALUES      (304,
                             CASE
                               WHEN @audit_groups_configured = 0 THEN 2
                               ELSE 3
                             END,
                             'Insufficient Auditing',
                             CASE
                               WHEN @audit_groups_configured = 0 THEN N'No server audit covering critical security events'
                               ELSE N'Server audit does not cover all critical security events'
                             END,
                             CASE
                               WHEN @audit_groups_configured = 0 THEN N'None of the audit action groups that record critical security events are covered by an enabled and running server audit specification.'
                               ELSE N'Some of the audit action groups that record critical security events are not covered by an enabled and running server audit specification.'
                             END
                             + CASE
                                 WHEN @missing_groups IS NOT NULL THEN @crlf + N'Not audited: ' + @missing_groups + N'.'
                                 ELSE N''
                               END
                             + CASE
                                 WHEN @filtered_groups IS NOT NULL THEN @crlf + N'Audited through an audit that has a filter predicate, so some events might not be recorded: ' + @filtered_groups + N'.'
                                 ELSE N''
                               END
                             + CASE
                                 WHEN @audit_runtime_read = 0 THEN @crlf + N'The runtime state of the audits could not be read, so enabled audits were assumed to be running.'
                                 ELSE N''
                               END,
                             N'Create a server audit and a server audit specification that cover the listed audit action groups and make sure they are enabled and running.'
                             + @crlf
                             + N'Send the audit output to a location that cannot be tampered with by the people being audited.',
                             N'https://learn.microsoft.com/en-us/sql/relational-databases/security/auditing/sql-server-audit-database-engine');
            END;
      END TRY
      BEGIN CATCH
          SELECT @error_message = ERROR_MESSAGE(),
                 @error_number = ERROR_NUMBER();

          INSERT INTO #Results
                      ([CheckID],
                       [Priority],
                       [Findings Group],
                       [Finding],
                       [Details],
                       [Recommendation])
          VALUES      (304,
                       50,
                       CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Insufficient Auditing' ELSE 'Check Failed' END,
                       N'Server audit coverage' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                       @error_message,
                       N'Review the error message for details on what went wrong.');
      END CATCH;
  END;
ELSE
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation])
      VALUES      (304,
                   50,
                   'Insufficient Auditing',
                   N'Server audit coverage - skipped',
                   N'The caller is not a member of sysadmin and has neither the VIEW ANY DEFINITION nor the ALTER ANY SERVER AUDIT permission, so server audits are not visible.',
                   N'Re-run the security checks using a login that is a member of the sysadmin role or has the VIEW ANY DEFINITION permission.');
  END;

/*linked server connections*/
/*sa catch-all*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 103                                                                                                                                              AS [CheckID],
       1                                                                                                                                                AS [Priority],
       'Linked Server Security'                                                                                                                                  AS [Findings Group],
       N'Linked server with [sa] as catch-all'                                                                                                          AS [Finding],
       N'Linked server ' + QUOTENAME([s].[name])
       + N' allows connections to "'
       + ISNULL([s].[data_source], [s].[name])
       + N'" using [sa] as a catch-all.' + @crlf
       + N'This means that everyone on this instance ('
       + @@SERVERNAME + N') interacts with "'
       + ISNULL([s].[data_source], [s].[name])
       + N'" using sysadmin privileges via the '
       + QUOTENAME([s].[name])
       + N' linked server connection.'                                                                                                                  AS [Details],
       N'Change the linked server security configuration to not use sa as a catch-all for logins that don''t have an explicit mapping.'
       + @crlf
       + N'Ideally, create specific mappings for each login that needs access and use a low-privilege account on the remote server for these mappings.' AS [Recommendation],
       N'https://vladdba.com/LinkedServers'                                                                                                             AS [URL]
FROM   sys.[servers] [s]
       INNER JOIN sys.[linked_logins] [l]
               ON [s].[server_id] = [l].[server_id]
WHERE  [s].[is_linked] = 1
       AND [l].[local_principal_id] = 0
       AND [l].[uses_self_credential] = 0
       AND [l].[remote_name] = N'sa'
/*non-sa catch-all*/
UNION ALL
SELECT 104,
       2,
       'Linked Server Security',
       N'Linked server with catch-all',
       N'Linked server ' + QUOTENAME([s].[name])
       + N' allows connections to "'
       + ISNULL([s].[data_source], [s].[name]) + N'" using '
       + QUOTENAME([l].[remote_name])
       + N' as a catch-all.' + @crlf
       + N'This means that everyone on this instance ('
       + @@SERVERNAME + N') interacts with "'
       + ISNULL([s].[data_source], [s].[name])
       + N'" using the same privileges as '
       + QUOTENAME([l].[remote_name]) + N' via the '
       + QUOTENAME([s].[name])
       + N' linked server connection.',
       N'Change the linked server security configuration to not use '
       + QUOTENAME([l].[remote_name])
       + N' as a catch-all for logins that don''t have an explicit mapping.'
       + @crlf
       + N'Ideally, create explicit mappings for each login that needs access and use a low-privilege account on the remote server for these mappings.',
       N'https://vladdba.com/LinkedServers'
FROM   sys.[servers] [s]
       INNER JOIN sys.[linked_logins] [l]
               ON [s].[server_id] = [l].[server_id]
WHERE  [s].[is_linked] = 1
       AND [l].[local_principal_id] = 0
       AND [l].[uses_self_credential] = 0
       AND ISNULL([l].[remote_name], N'') NOT IN ( N'sa', N'' )
/*use self catch-all*/
UNION ALL
SELECT 105,
       2,
       'Linked Server Security',
       N'Linked server using self-mapping',
       N'Linked server ' + QUOTENAME([s].[name])
       + N' allows connections to "'
       + ISNULL([s].[data_source], [s].[name]) + N'" using self-mapping.'
       + @crlf
       + N'This means that logins on this instance ('
       + @@SERVERNAME + N') can interact with "'
       + ISNULL([s].[data_source], [s].[name])
       + N'" if they have a matching login on the remote instance.',
       N'Review if the self-mapping configuration for '
       + QUOTENAME([s].[name])
       + N' is appropriate for your environment.'
       + @crlf
       + N'If not, consider changing the linked server security configuration to use explicit mappings for each login that needs access and'
       + @crlf
       + N'use a low-privilege account on the remote server for these mappings.',
       N'https://vladdba.com/LinkedServers'
FROM   sys.[servers] [s]
       INNER JOIN sys.[linked_logins] [l]
               ON [s].[server_id] = [l].[server_id]
WHERE  [s].[is_linked] = 1
       AND [l].[local_principal_id] = 0
       AND [l].[uses_self_credential] = 1
       AND [l].[remote_name] IS NULL
/*without a security context*/
UNION ALL
SELECT 106,
       3,
       'Linked Server Security',
       N'Linked server without a security context',
       N'Linked server ' + QUOTENAME([s].[name])
       + N' allows connections to "'
       + ISNULL([s].[data_source], [s].[name])
       + N'" without a security context.' + @crlf
       + N'This means that logins on this instance ('
       + @@SERVERNAME
       + N') can''t do anything on the remote instance if they''re not explicitly mapped to a remote login.',
       N'This is likely a misconfiguration, as there''s usually no reason to have a linked server that doesn''t allow any level of access.',
       N'https://vladdba.com/LinkedServers'
FROM   sys.[servers] [s]
       INNER JOIN sys.[linked_logins] [l]
               ON [s].[server_id] = [l].[server_id]
WHERE  [s].[is_linked] = 1
       AND [l].[local_principal_id] = 0
       AND [l].[uses_self_credential] = 0
       AND [l].[remote_name] IS NULL
/*explicit mapping to remote login*/
UNION ALL
SELECT 107,
       3,
       'Linked Server Security',
       N'Linked server with explicit mapping to remote login',
       N'Linked server ' + QUOTENAME([s].[name])
       + N' allows connections to "'
       + ISNULL([s].[data_source], [s].[name]) + N'" for '
       + QUOTENAME([p].name)
       + N' using explicit mapping to remote login '
       + QUOTENAME([l].[remote_name]) + N'.' + @crlf
       + N'This means that ' + QUOTENAME([p].name)
       + N' can interact with "' + ISNULL([s].[data_source], [s].[name])
       + N'" using the privileges of '
       + QUOTENAME([l].[remote_name]) + N' via the '
       + QUOTENAME([s].[name])
       + N' linked server connection.',
       N'Review if the remote login '
       + QUOTENAME([l].[remote_name])
       + N' respects the principle of least privilege for the tasks that '
       + QUOTENAME([p].name)
       + N' needs to perform on the remote server.',
       N'https://vladdba.com/LinkedServers'
FROM   sys.[servers] [s]
       INNER JOIN sys.[linked_logins] [l]
               ON [s].[server_id] = [l].[server_id]
       INNER JOIN sys.[server_principals] [p]
               ON [l].[local_principal_id] = [p].[principal_id]
WHERE  [s].[is_linked] = 1
       AND [l].[local_principal_id] <> 0
       AND [l].[uses_self_credential] = 0
       AND [l].[remote_name] IS NOT NULL
/*using impersonation*/
UNION ALL
SELECT 108,
       3,
       'Linked Server Security',
       N'Linked server using impersonation',
       N'Linked server ' + QUOTENAME([s].[name])
       + N' allows connections to "'
       + ISNULL([s].[data_source], [s].[name]) + N'" for '
       + QUOTENAME([p].name)
       + N' using impersonation.' + @crlf
       + N'This means that ' + QUOTENAME([p].name)
       + N' can interact with "' + ISNULL([s].[data_source], [s].[name])
       + N'" using their own privileges on the remote server via the '
       + QUOTENAME([s].[name])
       + N' linked server connection.',
       N'Review if the impersonation configuration for '
       + QUOTENAME([s].[name])
       + N' is appropriate for your environment'
       + @crlf + N'and if ' + QUOTENAME([p].name)
       + N' has the appropriate level of privileges on the remote server.',
       N'https://vladdba.com/LinkedServers'
FROM   sys.[servers] [s]
       INNER JOIN sys.[linked_logins] [l]
               ON [s].[server_id] = [l].[server_id]
       INNER JOIN sys.[server_principals] [p]
               ON [l].[local_principal_id] = [p].[principal_id]
WHERE  [s].[is_linked] = 1
       AND [l].[local_principal_id] <> 0
       AND [l].[uses_self_credential] = 1
       AND [l].[remote_name] IS NULL;

/*Database mail XPs*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 109,
       2,
       'Attack Surface',
       N'Database Mail XPs enabled',
       N'Database Mail extended stored procedures are enabled. This allows SQL Server to send emails, which can be used for alerts, notifications, or by applications.'
       + @crlf
       + N'While this is a common requirement, it can be abused by attackers to exfiltrate data, send phishing emails, or initiate denial of service attacks if they gain access to the instance.',
       N'If you don''t need Database Mail functionality, disable the Database Mail XPs configuration option.'
       + @crlf
       + N'If you do need it, make sure to have proper monitoring in place for any emails sent from the instance and review the Database Mail configuration to ensure it''s not being abused.',
       NULL
FROM   sys.[configurations]
WHERE  [name] = N'Database Mail XPs'
       AND [value_in_use] = 1;

/*clr enabled*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 110,
       2,
       'Remote Code Execution',
       N'CLR enabled',
       N'CLR integration allows .NET assemblies to run inside SQL Server. Even assemblies marked SAFE have had historical vulnerabilities allowing external resource access,'
       + @crlf
       + N'and UNSAFE assemblies can call unmanaged code with SQL Server process privileges.'
       + @crlf
       + N'On SQL Server 2017+, clr strict security should be used instead of relying on SAFE marking.',
       N'If you don''t need CLR integration, disable the CLR enabled configuration option.'
       + @crlf
       + N'If you do need it, make sure to use CLR strict security, follow Microsoft''s recommendation about CLR assembly security,'
       + @crlf
       + N'and have proper monitoring in place for any unusual activity related to CLR assemblies.',
       N'https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/clr-enabled-server-configuration-option?view=sql-server-ver16'
FROM   sys.[configurations]
WHERE  [name] = N'clr enabled'
       AND [value_in_use] = 1
       AND NOT EXISTS (SELECT 1
                       FROM   sys.[databases]
                       WHERE  [name] = 'SSISDB');

/*clr strict security - 2017+ only, the option exists but is meaningless on older versions*/
SELECT @clr_enabled = MAX(CASE WHEN [name] = N'clr enabled' THEN CAST([value_in_use] AS INT) ELSE 0 END),
       @clr_strict_security = MAX(CASE WHEN [name] = N'clr strict security' THEN CAST([value_in_use] AS INT) ELSE 0 END)
FROM   sys.[configurations]
WHERE  [name] IN ( N'clr enabled', N'clr strict security' );

IF ( @version >= 14
     AND @clr_enabled = 1
     AND @clr_strict_security = 0 )
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      VALUES      (111,
                   1,
                   'Remote Code Execution',
                   N'CLR enabled without CLR strict security',
                   N'CLR integration is enabled but the clr strict security option has been turned off.'
                   + @crlf
                   + N'Without it, SAFE and EXTERNAL_ACCESS assemblies are not required to be signed, and the SAFE permission set is no longer considered a security boundary by Microsoft.'
                   + @crlf
                   + N'This means anyone able to create an assembly in a TRUSTWORTHY database (or with the right permissions) can run arbitrary .NET code with the privileges of the SQL Server service account.',
                   N'Re-enable clr strict security and sign any assemblies that still need to be loaded (or whitelist them via sys.sp_add_trusted_assembly as a last resort).',
                   N'https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/clr-strict-security');
  END;

/*OLE automation procedures*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 112,
       2,
       'Remote Code Execution',
       N'OLE Automation Procedures enabled',
       N'OLE Automation allows SQL Server code to create and interact with COM objects, which can be used to interact with the file system,'
       + @crlf
       + N'registry, or network in ways similar to xp_cmdshell.',
       N'If not actively needed, it should be disabled to minimize the OS attack surface.',
       N'https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/ole-automation-procedures-server-configuration-option?view=sql-server-ver17'
FROM   master.sys.[configurations]
WHERE  [name] = N'Ole Automation Procedures'
       AND [value_in_use] = 1;

/*ad hoc distributed queries*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 113,
       2,
       'Attack Surface',
       N'Ad Hoc Distributed Queries enabled',
       N'OPENROWSET and OPENDATASOURCE with ad hoc distributed queries enabled allow SQL Server to read from external data sources, including local files.'
       + @crlf
       + N'In a SQL injection scenario, an attacker could leverage this to read arbitrary files accessible to the SQL Server service account.',
       N'If you don''t need ad hoc distributed query functionality, disable the Ad Hoc Distributed Queries configuration option.',
       N'https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/ad-hoc-distributed-queries-server-configuration-option?view=sql-server-ver17'
FROM   sys.[configurations]
WHERE  [name] = N'Ad Hoc Distributed Queries'
       AND [value_in_use] = 1;

/*cross-db ownership chaining*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 114,
       2,
       'Privilege Escalation Path',
       N'Cross-database ownership chaining enabled',
       N'Cross-database ownership chaining allows stored procedures and views in one database to access objects'
       + @crlf
       + N'in another database as long as the objects are owned by the same login, without needing explicit permissions.'
       + @crlf
       + N'While this can be useful for certain applications, it can also lead to users getting access to data they should not normally be able to access.',
       N'Review if cross-database ownership chaining is necessary for your environment.'
       + @crlf
       + N'If not, disable it to prevent unintended access across databases.',
       NULL
FROM   sys.[configurations]
WHERE  [name] = 'cross db ownership chaining'
       AND [value_in_use] = 1;

/*database level ownership chaining (master, msdb and tempdb have it on by design)*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Database],
             [Details],
             [Recommendation],
             [URL])
SELECT 408,
       2,
       'Privilege Escalation Path',
       N'Database with cross-database ownership chaining enabled',
       [name],
       N'Database ' + QUOTENAME([name])
       + N' has the DB_CHAINING option enabled.'
       + @crlf
       + N'This allows objects in this database to take part in ownership chains that span databases, so a user with access to a view or procedure in another database'
       + @crlf
       + N'owned by the same login can read or modify data in ' + QUOTENAME([name]) + N' without having been granted any permissions on it.',
       N'Review if cross-database ownership chaining is really needed for ' + QUOTENAME([name]) + N'.'
       + @crlf
       + N'If not, disable it with ALTER DATABASE ' + QUOTENAME([name]) + N' SET DB_CHAINING OFF;',
       N'https://learn.microsoft.com/en-us/sql/relational-databases/security/cross-db-ownership-chaining-server-configuration-option'
FROM   sys.[databases]
WHERE  [database_id] > 4
       AND [is_db_chaining_on] = 1
       AND [state] = 0;

/*startup stored procedures */
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 115,
       2,
       'Attack Surface',
       N'Startup stored procedure',
       N'Stored procedure [master].'
       + QUOTENAME([s].[name]) + N'.'
       + QUOTENAME([p].[name])
       + N' is configured to run automatically at SQL Server startup.'
       + @crlf
       + N'Startup stored procedures run with sysadmin privileges.'
       + @crlf
       + N'If an attacker can modify the code of a startup stored procedure, they can execute arbitrary code with those privileges every time SQL Server starts.'
       + @crlf
       + N'This makes startup stored procedures a high-value target for attackers looking to maintain persistence on an instance.',
       N'Review the code of any stored procedures configured to run at startup and ensure they are secure and necessary.',
       N'https://vladdba.com/StartupProcs'
FROM   master.sys.[procedures] AS [p]
       INNER JOIN master.sys.[schemas] AS [s]
               ON [p].[schema_id] = [s].[schema_id]
WHERE  [p].[is_auto_executed] = 1;

/*agent jobs running on startup*/
BEGIN TRY
    INSERT INTO #Results
                ([CheckID],
                 [Priority],
                 [Findings Group],
                 [Finding],
                 [Details],
                 [Recommendation],
                 [URL])
    SELECT 507                          AS [CheckID],
           2                            AS [Priority],
           'Attack Surface'             AS [Findings Group],
           N'Agent job runs at startup' AS [Finding],
           N'Agent job "' + [j].[name]
           + N'" is configured to run automatically at SQL Server Agent startup.'
           + @crlf
           + N'If a malicious job step is introduced, it runs with the Agent service account''s privileges'
           + @crlf
           + N'without requiring any explicit invocation, making it a viable persistence mechanism.',
           N'Review any agent jobs configured to run at startup and ensure they are secure and necessary.',
           NULL
    FROM   msdb.dbo.[sysschedules] [s]
           JOIN msdb.dbo.[sysjobschedules] [js]
             ON [s].[schedule_id] = [js].[schedule_id]
           JOIN msdb.dbo.[sysjobs] [j]
             ON [js].[job_id] = [j].[job_id]
    WHERE  [s].[freq_type] = 64
           AND [s].[enabled] = 1
           AND [j].[enabled] = 1;
END TRY
BEGIN CATCH
    SELECT @error_message = ERROR_MESSAGE(),
           @error_number = ERROR_NUMBER();

    INSERT INTO #Results
                ([CheckID],
                 [Priority],
                 [Findings Group],
                 [Finding],
                 [Database],
                 [Details],
                 [Recommendation])
    VALUES      (507,
                 50,
                 CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Attack Surface' ELSE 'Check Failed' END,
                 N'Agent job runs at startup' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                 N'msdb',
                 @error_message,
                 N'Review the error message for details on what went wrong.');
END CATCH;

/*remote access enabled*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 116,
       2,
       'Attack Surface',
       N'Remote access enabled',
       N'The remote access configuration allows stored procedure calls between SQL Server instances.'
       + @crlf
       + N'This is an older feature that is generally unnecessary in modern architectures.'
       + @crlf
       + 'Leaving it enabled when not needed increases the attack surface for lateral movement between servers.',
       N'If you don''t need remote access functionality, disable the Remote Access configuration option.',
       N'https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/configure-the-remote-access-server-configuration-option'
FROM   sys.[configurations]
WHERE  [name] = N'remote access'
       AND [value_in_use] = 1;


/* external rest endpoint enabled */
IF (@version >= 17)
  BEGIN
      SELECT @ext_rest_endpoint_enabled = COUNT (1) FROM [sys].[configurations]
      WHERE [name] = N'external rest endpoint enabled'
           AND [value_in_use] = 1;
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      SELECT 117,
             2,
             'Attack Surface',
             N'External REST endpoint enabled',
             N'The external REST endpoint feature is enabled, which allows SQL Server to interact with external REST APIs via sp_invoke_external_rest_endpoint.'
             + @crlf
             + N'This can be a security risk since sp_invoke_external_rest_endpoint can be used to exfiltrate data and even leverage it for command and control.',
             N'Review if the external REST endpoint functionality is required. If not, disable it to reduce the attack surface.'
             + @crlf
             + N'If you do need it, ensure access to sp_invoke_external_rest_endpoint is limited to users that actually need it,'
             + @crlf
             + N' review the code that leverages it, have proper firwall rules set in place on the host that only allow access to known safe REST API endpoints, and actively monitor its usage.',
             N'https://vladdba.com/sp_invoke_external_rest_endpoint'
      WHERE @ext_rest_endpoint_enabled = 1;

  END;

/*changes to security relevant options that are not in use yet - the checks above only look at the value currently in use*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 118,
       CASE
         WHEN [r].[increases_risk] = 1 THEN 2
         ELSE 3
       END,
       'Pending Configuration Changes',
       N'Pending change for the ' + [c].[name] + N' option',
       N'The ' + QUOTENAME([c].[name]) + N' option is configured to '
       + CAST([c].[value] AS NVARCHAR(20))
       + N' but the instance is currently running with '
       + CAST([c].[value_in_use] AS NVARCHAR(20)) + N'.'
       + @crlf
       + CASE
           WHEN [r].[increases_risk] = 1 THEN N'Once the change takes effect, the instance will be exposed to the risks associated with this configuration.'
           ELSE N'Until the change takes effect, the instance remains exposed to the risks associated with its current configuration.'
         END
       + @crlf
       + CASE
           WHEN [c].[is_dynamic] = 1 THEN N'The change takes effect as soon as anyone with ALTER SETTINGS permission runs RECONFIGURE.'
           ELSE N'The change takes effect the next time the instance restarts.'
         END,
       CASE
         WHEN [r].[increases_risk] = 1 THEN N'Make sure the pending change is intentional. If it isn''t, set the option back to its current value with sp_configure.'
         ELSE N'Apply the pending change (RECONFIGURE or an instance restart) if it is intended, so that the configuration is actually hardened.'
       END,
       NULL
FROM   sys.[configurations] AS [c]
       /*clr strict security is the only option where 1 is the safe value*/
       CROSS APPLY (SELECT CASE
                             WHEN [c].[name] = N'clr strict security'
                                  AND CAST([c].[value] AS BIGINT) < CAST([c].[value_in_use] AS BIGINT) THEN 1
                             WHEN [c].[name] <> N'clr strict security'
                                  AND CAST([c].[value] AS BIGINT) > CAST([c].[value_in_use] AS BIGINT) THEN 1
                             ELSE 0
                           END AS [increases_risk]) AS [r]
WHERE  CAST([c].[value] AS BIGINT) <> CAST([c].[value_in_use] AS BIGINT)
       AND [c].[name] IN ( N'xp_cmdshell', N'Ole Automation Procedures', N'clr enabled', N'clr strict security',
                           N'Ad Hoc Distributed Queries', N'Database Mail XPs', N'remote access',
                           N'cross db ownership chaining', N'external rest endpoint enabled' );

/*trustworthy databases and databases owned by privileged logins*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Database],
             [Details],
             [Recommendation],
             [URL])
SELECT 409,
       CASE
         WHEN [o].[is_trustworthy_on] = 1
              AND [o].[owner_privilege] IS NOT NULL THEN 1
         ELSE 2
       END,
       'Privilege Escalation Path',
       CASE
         WHEN [o].[is_trustworthy_on] = 1
              AND [o].[owner_privilege] IS NOT NULL THEN N'Trustworthy database with privileged owner'
         WHEN [o].[is_trustworthy_on] = 1 THEN N'Trustworthy database with non-privileged owner'
         ELSE N'Database owned by privileged login'
       END,
       [o].[name],
       N'Database ' + QUOTENAME([o].[name])
       + CASE
           WHEN [o].[is_trustworthy_on] = 1 THEN N' has the TRUSTWORTHY property enabled'
           ELSE N''
         END
       + CASE
           WHEN [o].[is_trustworthy_on] = 1 THEN N' and is owned by '
           ELSE N' is owned by '
         END
       + CASE
           WHEN [o].[owner_name] IS NULL THEN N'a login that no longer exists on this instance (SID ' + CONVERT(NVARCHAR(100), [o].[owner_sid], 1) + N')'
           ELSE QUOTENAME([o].[owner_name])
                + CASE
                    WHEN [o].[owner_privilege] IS NOT NULL THEN N' who ' + [o].[owner_privilege]
                    ELSE N''
                  END
         END
       + N'.' + @crlf
       + CASE
           WHEN [o].[is_trustworthy_on] = 1
                AND [o].[owner_privilege] IS NOT NULL THEN N'Any db_owner member (or anyone who can create or modify objects that run as the database owner) in this database can leverage the TRUSTWORTHY setting to escalate their privileges to the owner''s server level privileges.'
           WHEN [o].[is_trustworthy_on] = 1 THEN N'Even when the database owner is not privileged, TRUSTWORTHY ON allows code running in the database to be trusted in a broader server context.'
                                                 + @crlf
                                                 + N'This loosens the default security boundary between the database and the instance, and becomes a sysadmin escalation path the moment the owner is changed to a privileged login.'
           ELSE N'When a database is owned by a privileged login, db_owner members can impersonate the database owner within the database,'
                + @crlf
                + N'and if TRUSTWORTHY ever gets enabled, this extends to the owner''s server-level privileges.'
         END,
       CASE
         WHEN [o].[is_trustworthy_on] = 1 THEN N'Review if the TRUSTWORTHY property needs to be enabled for ' + QUOTENAME([o].[name]) + N'.' + @crlf
         ELSE N''
       END
       + N'Consider changing the database owner to a non-privileged, ideally disabled, login, and ensure that only trusted principals have access to modify objects in the database.',
       N'https://vladdba.com/TrustworthySysadmin'
FROM   (SELECT [d].[name],
               [d].[is_trustworthy_on],
               [d].[owner_sid],
               [p].[name] AS [owner_name],
               CASE
                 WHEN [p].[sid] = 0x01 THEN N'is the sa login'
                 WHEN EXISTS (SELECT 1
                              FROM   sys.[server_role_members] AS [rm]
                                     INNER JOIN sys.[server_principals] AS [r]
                                             ON [rm].[role_principal_id] = [r].[principal_id]
                              WHERE  [rm].[member_principal_id] = [p].[principal_id]
                                     AND [r].[name] = N'sysadmin') THEN N'is a member of the sysadmin role'
                 WHEN EXISTS (SELECT 1
                              FROM   sys.[server_permissions] AS [sp]
                                     WHERE  [sp].[grantee_principal_id] = [p].[principal_id]
                                     AND [sp].[class] = 100
                                     AND [sp].[type] = 'CL'
                                     AND [sp].[state] IN ( 'G', 'W' )) THEN N'has the CONTROL SERVER permission'
                 WHEN EXISTS (SELECT 1
                              FROM   sys.[server_permissions] AS [sp]
                              WHERE  [sp].[grantee_principal_id] = [p].[principal_id]
                                     AND [sp].[class] = 100
                                     AND [sp].[type] = 'IAL'
                                     AND [sp].[state] IN ( 'G', 'W' )) THEN N'has the IMPERSONATE ANY LOGIN permission'
                 WHEN EXISTS (SELECT 1
                              FROM   sys.[server_role_members] AS [rm]
                                     INNER JOIN sys.[server_principals] AS [r]
                                             ON [rm].[role_principal_id] = [r].[principal_id]
                              WHERE  [rm].[member_principal_id] = [p].[principal_id]
                                     AND [r].[name] = N'securityadmin') THEN N'is a member of the securityadmin role'
               END        AS [owner_privilege]
        FROM   sys.[databases] AS [d]
               LEFT JOIN sys.[server_principals] AS [p]
                      ON [d].[owner_sid] = [p].[sid]
        WHERE  [d].[database_id] > 4
               AND [d].[state] = 0
               AND [d].[source_database_id] IS NULL) AS [o]
WHERE  [o].[is_trustworthy_on] = 1
        OR [o].[owner_privilege] IS NOT NULL
ORDER  BY [o].[is_trustworthy_on] DESC,
          [o].[name];

/*databases owned by a login that no longer exists - TRUSTWORTHY databases are already covered by the check above*/
IF ( @can_view_all_logins = 1 )
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Database],
                   [Details],
                   [Recommendation],
                   [URL])
      SELECT 411,
             2,
             'Insufficient Hardening',
             N'Database owner is not a valid login',
             [d].[name],
             N'Database ' + QUOTENAME([d].[name])
             + N' is owned by a login that no longer exists on this instance (SID '
             + CONVERT(NVARCHAR(100), [d].[owner_sid], 1) + N').'
             + @crlf
             + N'Anyone who can create a login with that SID (CREATE LOGIN ... WITH SID) becomes the owner of the database and gets all the permissions that come with it.'
             + @crlf
             + N'Orphaned ownership can also cause failures in cross-database access and in features that rely on the database owner.',
             N'Change the owner of the database to an appropriate login, ideally a dedicated, disabled, non-privileged one, with ALTER AUTHORIZATION ON DATABASE::'
             + QUOTENAME([d].[name]) + N' TO [login_name];',
             NULL
      FROM   sys.[databases] AS [d]
             LEFT JOIN sys.[server_principals] AS [p]
                    ON [d].[owner_sid] = [p].[sid]
      WHERE  [d].[database_id] > 4
             AND [d].[state] = 0
             AND [d].[source_database_id] IS NULL
             AND [d].[is_trustworthy_on] = 0
             AND [d].[owner_sid] IS NOT NULL
             AND [p].[sid] IS NULL
      ORDER  BY [d].[name];
  END;
ELSE
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation],
                   [URL])
      VALUES      (411,
                   50,
                   'Insufficient Hardening',
                   N'Database owner is not a valid login - skipped',
                   N'The caller is not a member of sysadmin and does not have VIEW ANY DEFINITION, so not all logins are visible and database owners cannot be validated.',
                   N'Re-run the security checks using a login that is a member of the sysadmin role or has the VIEW ANY DEFINITION permission.',
                   NULL);
  END;

/*permissions granted to public server role*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 207,
       2,
       'Excessive Privileges',
       N'Permission granted to public server role',
       N'The ' + [perm].[permission_name]
       + N' permission is granted to the public server role'
       + CASE
           WHEN [perm].[class] = 101 THEN N' on login ' + QUOTENAME(SUSER_NAME([perm].[major_id]))
           WHEN [perm].[class] = 105 THEN N' on endpoint ' + QUOTENAME((SELECT [e].[name] FROM sys.[endpoints] AS [e] WHERE [e].[endpoint_id] = [perm].[major_id]))
           ELSE N''
         END
       + N'.'
       + @crlf
       + N'Since every login is a member of the public role, this permission is effectively granted to all logins on the instance.',
       N'Revoke the ' + [perm].[permission_name]
       + N' permission from the public server role.'
       + @crlf
       + N'If it''s necessary for some logins to have this permission, consider creating a custom server role,'
       + @crlf
       + N'granting the permission to that role, and then adding only the necessary logins to it.',
       NULL
FROM   sys.[server_permissions] AS [perm]
       INNER JOIN sys.[server_principals] AS [pri]
               ON [perm].[grantee_principal_id] = [pri].[principal_id]
WHERE  [pri].[name] = N'public'
       AND [perm].[state] IN ( 'G', 'W' )
       AND [perm].[type] NOT IN ( 'VWDB', 'CO', 'IAL', 'CL' );

/*high privilege permissions granted to public server role*/
INSERT INTO #Results
            ([CheckID],
             [Priority],
             [Findings Group],
             [Finding],
             [Details],
             [Recommendation],
             [URL])
SELECT 208,
       1,
       'Privilege Escalation Path',
       N'High-privilege permission granted to public server role',
       N'The ' + [perm].[permission_name]
       + N' permission is granted to the public server role, which is a high-privilege permission.'
       + @crlf
       + N'This permission can be leveraged to perform a privilege escalation to sysadmin.'
       + @crlf
       + N'Since every login is a member of the public role, this permission is effectively granted to all logins on the instance.',
       N'Revoke the ' + [perm].[permission_name]
       + N' permission from the public server role immediately.',
       N'https://vladdba.com/PrivEscPermissions'
FROM   sys.[server_permissions] AS [perm]
       INNER JOIN sys.[server_principals] AS [pri]
               ON [perm].[grantee_principal_id] = [pri].[principal_id]
WHERE  [pri].[name] = N'public'
       AND [perm].[state] IN ( 'G', 'W' )
       AND [perm].[class] = 100
       AND [perm].[type] IN ( 'IAL', 'CL' );

/*database level checks*/
INSERT INTO #Databases
            ([ID],
             [DBName])
SELECT [d].[database_id],
       [d].[name]
FROM   sys.[databases] [d]
WHERE  HAS_DBACCESS([d].[name]) = 1
       AND ( @is_sysadmin = 1
              OR HAS_PERMS_BY_NAME(QUOTENAME([d].[name]), 'DATABASE', 'VIEW DEFINITION') = 1 )
       AND LOWER([d].[name]) NOT IN ( N'dbatools', N'dbadmin', N'dbmaintenance', N'gcloud_cloudsqladmin',
                                      N'rdsadmin', N'rdsadmininternal', N'ssisdb', N'tempdb')
       AND [d].[state] = 0;

/*report visible databases omitted because their metadata cannot be inspected*/
INSERT INTO #Results
            ([CheckID], [Priority], [Findings Group], [Finding], [Database], [Details], [Recommendation])
SELECT [checks].[CheckID],
       50,
       [checks].[Findings Group],
       [checks].[Finding] + N' - skipped',
       [d].[name],
       CASE
         WHEN ISNULL(HAS_DBACCESS([d].[name]), 0) = 0 THEN N'Check skipped because the login cannot access this database.'
         ELSE N'Check skipped because the login cannot view this database''s metadata.'
       END,
       N'Grant database access and VIEW DEFINITION, or run the checks as sysadmin.'
FROM   sys.[databases] AS [d]
       CROSS JOIN (VALUES (401, 'Excessive Privileges', N'db_owner role membership'),
                          (402, 'Excessive Privileges', N'Powerful database role membership'),
                          (403, 'Excessive Privileges', N'Nested roles'),
                          (404, 'Excessive Privileges', N'guest user enabled'),
                          (405, 'Remote Code Execution', N'CLR assembly'),
                          (406, 'Excessive Privileges', N'Permission granted to public database role'),
                          (407, 'Excessive Privileges', N'EXECUTE ANY EXTERNAL ENDPOINT permission granted to database user or role'),
                          (410, 'Insufficient Hardening', N'Orphaned database user')) AS [checks] ([CheckID], [Findings Group], [Finding])
WHERE  [d].[state] = 0
       AND LOWER([d].[name]) NOT IN ( N'dbatools', N'dbadmin', N'dbmaintenance', N'gcloud_cloudsqladmin',
                                      N'rdsadmin', N'rdsadmininternal', N'ssisdb', N'tempdb')
       AND NOT EXISTS (SELECT 1 FROM #Databases AS [included] WHERE [included].[ID] = [d].[database_id])
       AND ( [checks].[CheckID] <> 404 OR [d].[name] NOT IN ( N'master', N'msdb' ) )
       AND ( [checks].[CheckID] NOT IN ( 406, 407, 410 )
              OR ( [d].[database_id] > 4 AND [d].[source_database_id] IS NULL ) )
       AND ( [checks].[CheckID] <> 406 OR @version >= 12 )
       AND ( [checks].[CheckID] <> 407 OR ( @version >= 17 AND @ext_rest_endpoint_enabled = 1 ) )
       AND ( [checks].[CheckID] <> 410 OR ( @version >= 11 AND @can_view_all_logins = 1 ) );

/*databases that are safe to query for permissions - excludes snapshots and non-readable AG secondaries (AG DMVs exist only on 2012+ and need VIEW SERVER STATE)*/
BEGIN TRY
    IF ( @version >= 11 )
      BEGIN
          UPDATE #Databases
          SET    [SFPPC] = 1
          WHERE  [ID] IN (SELECT [database_id]
                          FROM   sys.[databases]
                          WHERE  [database_id] > 4
                                 AND [state] = 0
                                 AND [source_database_id] IS NULL /* exclude snapshot databases */
                                 AND [name] NOT IN (SELECT [adc].[database_name]
                                                    FROM   sys.[availability_replicas] AS [ar]
                                                           JOIN sys.[availability_databases_cluster] [adc]
                                                             ON [adc].[group_id] = [ar].[group_id]
                                                    WHERE  [ar].[secondary_role_allow_connections] = 0
                                                           AND [ar].[replica_server_name] = @@SERVERNAME
                                                           AND sys.fn_hadr_is_primary_replica([adc].[database_name]) = 0));
      END;
    ELSE
      BEGIN
          UPDATE #Databases
          SET    [SFPPC] = 1
          WHERE  [ID] IN (SELECT [database_id]
                          FROM   sys.[databases]
                          WHERE  [database_id] > 4
                                 AND [state] = 0
                                 AND [source_database_id] IS NULL);
      END;
END TRY
BEGIN CATCH
    /*without VIEW SERVER STATE we cannot tell AG secondaries apart, so only databases that are definitely readable get checked*/
    UPDATE #Databases
    SET    [SFPPC] = 1
    WHERE  [ID] IN (SELECT [database_id]
                    FROM   sys.[databases]
                    WHERE  [database_id] > 4
                           AND [state] = 0
                           AND [source_database_id] IS NULL
                           AND DATABASEPROPERTYEX([name], 'Updateability') = 'READ_WRITE');
END CATCH;


/*orphaned database users can only be told apart from valid ones if all logins are visible*/
IF ( @can_view_all_logins = 0
     AND @version >= 11 )
  BEGIN
      INSERT INTO #Results
                  ([CheckID],
                   [Priority],
                   [Findings Group],
                   [Finding],
                   [Details],
                   [Recommendation])
      VALUES      (410,
                   50,
                   'Insufficient Hardening',
                   N'Orphaned database user - skipped',
                   N'The caller is not a member of sysadmin and does not have VIEW ANY DEFINITION, so not all logins are visible and database users cannot be validated.',
                   N'Re-run the security checks using a login that is a member of the sysadmin role or has the VIEW ANY DEFINITION permission.');
  END;

/*All database level checks are handled in this cursor*/
DECLARE db_cursor CURSOR LOCAL STATIC READ_ONLY FORWARD_ONLY FOR
  SELECT [SFPPC],
         [DBName]
  FROM   #Databases;

OPEN db_cursor;

FETCH NEXT FROM db_cursor INTO @safe_for_ppc, @db_name;

/*
Database names are never concatenated into string literals inside the dynamic SQL - QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT is evaluated 
in the target database instead - so a maliciously named database cannot inject code that would run with the caller's privileges.
*/
WHILE @@FETCH_STATUS = 0
  BEGIN
      SET @quoted_db_name = QUOTENAME(@db_name);

      /*db_owner role membership*/
      SELECT @sql = N'USE ' + @quoted_db_name + N';' + @crlf
                    + N'SELECT 401, 2, ''Excessive Privileges'', N''db_owner role membership'','
                    + @crlf + N'DB_NAME(), N''In '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N'', the user ''+QUOTENAME(u.[name]) +N'' is a member of the db_owner role.'
                    + @crlf
                    + N'The db_owner role grants complete control over the database, including the ability to change permissions for other users,'
                    + @crlf
                    + N'drop any object, and in some configurations execute commands as the database owner.'','
                    + @crlf
                    + N'N''Review if db_owner role membership is required for this user. If not, remove them from the db_owner role.'''
                    + @crlf + N'FROM sys.database_role_members m'
                    + @crlf
                    + N'INNER JOIN sys.database_principals u ON m.member_principal_id = u.principal_id'
                    + @crlf
                    + N'INNER JOIN sys.database_principals r ON m.role_principal_id = r.principal_id'
                    + @crlf
                    + N'WHERE u.name NOT IN (N''dbo'',N''RSExecRole'') AND u.[type] <> ''R'' AND r.name = ''db_owner'' OPTION (RECOMPILE);';

      BEGIN TRY
          INSERT INTO #Results
                      ([CheckID],
                       [Priority],
                       [Findings Group],
                       [Finding],
                       [Database],
                       [Details],
                       [Recommendation])
          EXEC sp_executesql
            @sql;
      END TRY
      BEGIN CATCH
          SELECT @error_message = ERROR_MESSAGE(),
                 @error_number = ERROR_NUMBER();

          INSERT INTO #Results
                      ([CheckID],
                       [Priority],
                       [Findings Group],
                       [Finding],
                       [Database],
                       [Details],
                       [Recommendation])
          VALUES      (401,
                       50,
                       CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Excessive Privileges' ELSE 'Check Failed' END,
                       N'db_owner role membership' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                       @db_name,
                       @error_message,
                       N'Review the error message for details on what went wrong and address any issues with the dynamic SQL execution.');
      END CATCH;

      /*db_accessadmin ,db_securityadmin ,db_ddladmin role membership*/
      SELECT @sql = N'USE ' + @quoted_db_name + N';' + @crlf
                    + N'SELECT 402, 2, ''Excessive Privileges'', N''Powerful database role membership'','
                    + @crlf + N'DB_NAME(), N''In '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N'', the user ''+QUOTENAME(u.[name]) +N'' is a member of the ''+QUOTENAME(r.[name]) +N'' role.'
                    + @crlf
                    + N'db_accessadmin, db_securityadmin, and db_ddladmin roles grant elevated abilities including managing user access, modifying permissions, and altering schema.'
                    + @crlf
                    + N'These roles are often assigned unnecessarily and can be used to create backdoor accounts or escalate permissions within the database.'','
                    + @crlf
                    + N'N''Review if membership in the ''+QUOTENAME(r.[name]) +N'' role is required for ''+QUOTENAME(u.[name]) +N''. If not, remove them from these roles.'''
                    + @crlf + N'FROM sys.database_role_members m'
                    + @crlf
                    + N'INNER JOIN sys.database_principals u ON m.member_principal_id = u.principal_id'
                    + @crlf
                    + N'INNER JOIN sys.database_principals r ON m.role_principal_id = r.principal_id'
                    + @crlf
                    + N'WHERE u.name NOT IN (N''dbo'',N''RSExecRole'') AND u.[type] <> ''R'' AND r.name IN (N''db_accessadmin'' , N''db_securityadmin'' , N''db_ddladmin'') OPTION (RECOMPILE);';

      BEGIN TRY
          INSERT INTO #Results
                                          ([CheckID],
                                           [Priority],
                       [Findings Group],
                       [Finding],
                       [Database],
                       [Details],
                       [Recommendation])
          EXEC sp_executesql
            @sql;
      END TRY
      BEGIN CATCH
          SELECT @error_message = ERROR_MESSAGE(),
                 @error_number = ERROR_NUMBER();

          INSERT INTO #Results
                      ([CheckID],
                       [Priority],
                       [Findings Group],
                       [Finding],
                       [Database],
                       [Details],
                       [Recommendation])
          VALUES      (402,
                       50,
                       CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Excessive Privileges' ELSE 'Check Failed' END,
                       N'Powerful database role membership' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                       @db_name,
                       @error_message,
                       N'Review the error message for details on what went wrong and address any issues with the dynamic SQL execution.');
      END CATCH;

      /*nested roles*/
      SELECT @sql = N'USE ' + @quoted_db_name + N';' + @crlf
                    + N'SELECT 403, 3, ''Excessive Privileges'', N''Nested roles'','
                    + @crlf + N'DB_NAME(), N''In '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N'', the role ''+QUOTENAME(u.[name]) +N'' is a member of the ''+QUOTENAME(r.[name]) +N'' role.'
                    + @crlf
                    + N'Nested role memberships can lead to unintended privilege escalation if not properly managed, as permissions granted to a role are inherited by all its members.'','
                    + @crlf
                    + N'''Remove ''+QUOTENAME(u.[name]) +N'' from ''+QUOTENAME(r.[name]) +N'' and explicitly grant it the required permissions.'''
                    + @crlf + N'FROM sys.database_role_members m'
                    + @crlf
                    + N'INNER JOIN sys.database_principals u ON m.member_principal_id = u.principal_id'
                    + @crlf
                    + N'INNER JOIN sys.database_principals r ON m.role_principal_id = r.principal_id'
                    + @crlf
                    + N'WHERE u.name NOT IN (''dbo'',''RSExecRole'') AND u.[type] = ''R'''
                    + @crlf
                    + N'AND (r.principal_id >= 16384 AND r.principal_id <= 16393) OPTION (RECOMPILE);';

      BEGIN TRY
          INSERT INTO #Results
                                          ([CheckID],
                                           [Priority],
                       [Findings Group],
                       [Finding],
                       [Database],
                       [Details],
                       [Recommendation])
          EXEC sp_executesql
            @sql;
      END TRY
      BEGIN CATCH
          SELECT @error_message = ERROR_MESSAGE(),
                 @error_number = ERROR_NUMBER();

          INSERT INTO #Results
                      ([CheckID],
                       [Priority],
                       [Findings Group],
                       [Finding],
                       [Database],
                       [Details],
                       [Recommendation])
          VALUES      (403,
                       50,
                       CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Excessive Privileges' ELSE 'Check Failed' END,
                       N'Nested roles' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                       @db_name,
                       @error_message,
                       N'Review the error message for details on what went wrong and address any issues with the dynamic SQL execution.');
      END CATCH;

      /*guest user with CONNECT - enabled by design in master, msdb and tempdb*/
      IF ( @db_name NOT IN ( N'master', N'msdb' ) )
        BEGIN
            SELECT @sql = N'USE ' + @quoted_db_name + N';' + @crlf
                          + N'SELECT 404, 2, ''Excessive Privileges'', N''guest user enabled'','
                          + @crlf + N'DB_NAME(), N''The guest user has CONNECT permission in '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N''.'
                          + @crlf
                          + N'Any login on the instance, even those without a user mapped in this database, can connect to it as guest and use whatever permissions'
                          + @crlf
                          + N'have been granted to guest or to the public role, including objects that are accessible via ownership chaining.'','
                          + @crlf
                          + N'N''Unless the application explicitly depends on it, disable it with REVOKE CONNECT FROM guest; while in the context of '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N''.'''
                          + @crlf + N'FROM sys.database_permissions AS p'
                          + @crlf
                          + N'WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N''guest'') AND p.class = 0 AND p.[type] = ''CO'' AND p.[state] = ''G'' OPTION (RECOMPILE);';

            BEGIN TRY
                INSERT INTO #Results
                                                      ([CheckID],
                                                       [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation])
                EXEC sp_executesql
                  @sql;
            END TRY
            BEGIN CATCH
                SELECT @error_message = ERROR_MESSAGE(),
                       @error_number = ERROR_NUMBER();

                INSERT INTO #Results
                            ([CheckID],
                             [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation])
                VALUES      (404,
                             50,
                             CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Excessive Privileges' ELSE 'Check Failed' END,
                             N'guest user enabled' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                             @db_name,
                             @error_message,
                             N'Review the error message for details on what went wrong and address any issues with the dynamic SQL execution.');
            END CATCH;
        END;

      /*UNSAFE and EXTERNAL_ACCESS CLR assemblies*/
      SELECT @sql = N'USE ' + @quoted_db_name + N';' + @crlf
                    + N'SELECT 405, CASE WHEN ' + CAST(@clr_enabled AS NCHAR(1)) + N' = 0 THEN 3 WHEN a.permission_set = 3 THEN 1 ELSE 2 END, ''Remote Code Execution'','
                    + @crlf + N'CASE a.permission_set WHEN 3 THEN N''UNSAFE'' ELSE N''EXTERNAL_ACCESS'' END + N'' CLR assembly'','
                    + @crlf + N'DB_NAME(), N''Assembly '' + QUOTENAME(a.name) + N'' in '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N'' is registered with the '' + a.permission_set_desc COLLATE DATABASE_DEFAULT + N'' permission set.'
                    + @crlf
                    + N''' + CASE WHEN a.permission_set = 3 THEN N''UNSAFE assemblies can call unmanaged code and interact with the OS with the privileges of the SQL Server service account, just like xp_cmdshell.'''
                    + @crlf
                    + N'ELSE N''EXTERNAL_ACCESS assemblies can access the file system, network, registry and environment variables with the privileges of the SQL Server service account.'' END'
                    + CASE
                        WHEN @clr_enabled = 0 THEN N' + N''' + @crlf + N'CLR integration is currently disabled, so the assembly cannot execute until someone enables it.'''
                        ELSE N''
                      END + N','
                    + @crlf
                    + N'N''Review the code of the assembly, confirm it is signed by a trusted certificate or asymmetric key, and make sure only trusted principals can alter it or create new assemblies in '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N''.'','
                    + @crlf
                    + N'N''https://learn.microsoft.com/en-us/sql/relational-databases/clr-integration/security/clr-integration-code-access-security'''
                    + @crlf + N'FROM sys.assemblies AS a'
                    + @crlf
                    + N'WHERE a.is_user_defined = 1 AND a.permission_set IN (2, 3) OPTION (RECOMPILE);';

      BEGIN TRY
          INSERT INTO #Results
                                          ([CheckID],
                                           [Priority],
                       [Findings Group],
                       [Finding],
                       [Database],
                       [Details],
                       [Recommendation],
                       [URL])
          EXEC sp_executesql
            @sql;
      END TRY
      BEGIN CATCH
          SELECT @error_message = ERROR_MESSAGE(),
                 @error_number = ERROR_NUMBER();

          INSERT INTO #Results
                      ([CheckID],
                       [Priority],
                       [Findings Group],
                       [Finding],
                       [Database],
                       [Details],
                       [Recommendation])
          VALUES      (405,
                       50,
                       CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Remote Code Execution' ELSE 'Check Failed' END,
                       N'CLR assembly' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                       @db_name,
                       @error_message,
                       N'Review the error message for details on what went wrong and address any issues with the dynamic SQL execution.');
      END CATCH;

      /*explicit permissions granted to public*/
      IF ( @safe_for_ppc = 1
           AND @version >= 12 )
        BEGIN
            SELECT @sql = CAST(N'USE ' + @quoted_db_name + N';' AS NVARCHAR(MAX)) + @crlf
                          + N'SELECT 406, 2, ''Excessive Privileges'','
                          + @crlf
                          + N'N''Permission granted to public database role'','
                          + @crlf + N'DB_NAME(), N''In '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT'
                          + N' + N'' the [public] role has been granted the "'' + per.permission_name + N''" permission on the object ['''
                          + N'+ ISNULL(CASE per.class' + @crlf
                          + N'WHEN 0 THEN db_name()' + @crlf
                          + N'WHEN 3 THEN schema_name(major_id)'
                          + @crlf + N'WHEN 4 THEN printarget.NAME' + @crlf
                          + N'WHEN 5 THEN asm.NAME' + @crlf
                          + N'WHEN 6 THEN type_name(major_id)' + @crlf
                          + N'WHEN 10 THEN xmlsc.NAME' + @crlf
                          + N'WHEN 15 THEN msgt.NAME COLLATE DATABASE_DEFAULT'
                          + @crlf
                          + N'WHEN 16 THEN svcc.NAME COLLATE DATABASE_DEFAULT'
                          + @crlf
                          + N'WHEN 17 THEN svcs.NAME COLLATE DATABASE_DEFAULT'
                          + @crlf
                          + N'WHEN 18 THEN rsb.NAME COLLATE DATABASE_DEFAULT'
                          + @crlf
                          + N'WHEN 19 THEN rts.NAME COLLATE DATABASE_DEFAULT'
                          + @crlf + N'WHEN 23 THEN ftc.NAME' + @crlf
                          + N'WHEN 24 THEN sym.NAME' + @crlf
                          + N'WHEN 25 THEN crt.NAME' + @crlf
                          + N'WHEN 26 THEN asym.NAME' + @crlf
                          + N'ELSE N''class '' + CAST(per.class AS NVARCHAR(10)) + N'' / id '' + CAST(per.major_id AS NVARCHAR(10))' + @crlf
                          + N'END, N''<unknown>'') + '']' + @crlf
                          + N'Permissions granted to the public fixed database role apply to all users of the database, including any potential attackers who gain access'','
                          + @crlf
                          + N'N''Revoke the "'' + per.permission_name + ''" permission from the public database role and grant it only to specific users, groups, or roles that require it.'''
                          + @crlf
                          + N'FROM sys.database_permissions AS per'
                          + @crlf
                          + N'LEFT JOIN sys.database_principals AS prin ON per.grantee_principal_id = prin.principal_id'
                          + @crlf
                          + N'LEFT JOIN sys.assemblies AS asm ON per.major_id = asm.assembly_id'
                          + @crlf
                          + N'LEFT JOIN sys.xml_schema_collections AS xmlsc ON per.major_id = xmlsc.xml_collection_id'
                          + @crlf
                          + N'LEFT JOIN sys.service_message_types AS msgt ON per.major_id = msgt.message_type_id'
                          + @crlf
                          + N'LEFT JOIN sys.service_contracts AS svcc ON per.major_id = svcc.service_contract_id'
                          + @crlf
                          + N'LEFT JOIN sys.services AS svcs ON per.major_id = svcs.service_id'
                          + @crlf
                          + N'LEFT JOIN sys.remote_service_bindings AS rsb ON per.major_id = rsb.remote_service_binding_id'
                          + @crlf
                          + N'LEFT JOIN sys.routes AS rts ON per.major_id = rts.route_id'
                          + @crlf
                          + N'LEFT JOIN sys.database_principals AS printarget ON per.major_id = printarget.principal_id'
                          + @crlf
                          + N'LEFT JOIN sys.symmetric_keys AS sym ON per.major_id = sym.symmetric_key_id'
                          + @crlf
                          + N'LEFT JOIN sys.asymmetric_keys AS asym ON per.major_id = asym.asymmetric_key_id'
                          + @crlf
                          + N'LEFT JOIN sys.certificates AS crt ON per.major_id = crt.certificate_id'
                          + @crlf
                          + N'LEFT JOIN sys.fulltext_catalogs AS ftc ON per.major_id = ftc.fulltext_catalog_id'
                          + @crlf
                          + N'WHERE per.grantee_principal_id = DATABASE_PRINCIPAL_ID(''public'')'
                          + @crlf
                          + N'AND class <> 1 /* object and column level permissions (class = 1) are intentionally left out to keep the noise down */'
                          + @crlf + N'AND [state] IN (''G'',''W'')'
                          + @crlf + N'AND NOT (' + @crlf + N'  per.class = 0'
                          + @crlf + N'AND prin.NAME = ''public''' + @crlf
                          + N'AND per.major_id = 0' + @crlf
                          + N'AND per.minor_id = 0' + @crlf
                          + N'AND permission_name IN (N''VIEW ANY COLUMN ENCRYPTION KEY DEFINITION'''
                          + @crlf
                          + N',N''VIEW ANY COLUMN MASTER KEY DEFINITION'')) OPTION (RECOMPILE);';

            BEGIN TRY
                INSERT INTO #Results
                                                      ([CheckID],
                                                       [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation])
                EXEC sp_executesql
                  @sql;
            END TRY
            BEGIN CATCH
                SELECT @error_message = ERROR_MESSAGE(),
                       @error_number = ERROR_NUMBER();

                INSERT INTO #Results
                            ([CheckID],
                             [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation])
                VALUES      (406,
                             50,
                             CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Excessive Privileges' ELSE 'Check Failed' END,
                             N'Permission granted to public database role' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                             @db_name,
                             @error_message,
                             N'Review the error message for details on what went wrong and address any issues with the dynamic SQL execution.');
            END CATCH;
        END;

      /* EXECUTE ANY EXTERNAL ENDPOINT permission granted to database user or role */
      IF ( @safe_for_ppc = 1
           AND @version >= 17
           AND @ext_rest_endpoint_enabled = 1 )
        BEGIN
            SELECT @sql = CAST(N'USE ' + @quoted_db_name + N';' AS NVARCHAR(MAX)) + @crlf
                          + N'SELECT 407, 2, ''Excessive Privileges'','
                          + @crlf
                          + N'N''EXECUTE ANY EXTERNAL ENDPOINT permission granted to database user or role'','
                          + @crlf + N'DB_NAME(), N''In '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N'' the '' + QUOTENAME([dp].[name]) + N'' principal has been granted the "EXECUTE ANY EXTERNAL ENDPOINT" permission'' + CASE WHEN [perm].[state] = ''W'' THEN N'' (WITH GRANT OPTION)'' ELSE '''' END + N''.'
                          + @crlf + N'This permission allows the principal to execute sp_invoke_external_rest_endpoint, which can be leveraged to exfiltrate data or perform command and control operations.'','
                          + @crlf + N'N''Review if the EXECUTE ANY EXTERNAL ENDPOINT permission is required for '' + QUOTENAME([dp].[name]) + N''. If not, revoke it.'
                          + @crlf + N'If it is required, ensure that the principal is trusted and that its usage of sp_invoke_external_rest_endpoint is monitored and restricted to known safe endpoints.'','
                          + @crlf + N'N''https://vladdba.com/sp_invoke_external_rest_endpoint'''
                          + @crlf + N'FROM [sys].[database_permissions] [perm]'
                          + @crlf + N'INNER JOIN [sys].[database_principals] [dp]'
                          + @crlf + N'ON [perm].[grantee_principal_id] = [dp].[principal_id]'
                          + @crlf + N'WHERE [perm].[type] = ''EAEE'' AND [perm].[state] IN (''G'',''W'') OPTION (RECOMPILE);';

            BEGIN TRY
                INSERT INTO #Results
                                                      ([CheckID],
                                                       [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation],
                             [URL])
                EXEC sp_executesql
                  @sql;
            END TRY
            BEGIN CATCH
                SELECT @error_message = ERROR_MESSAGE(),
                       @error_number = ERROR_NUMBER();

                INSERT INTO #Results
                            ([CheckID],
                             [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation])
                VALUES      (407,
                             50,
                             CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Excessive Privileges' ELSE 'Check Failed' END,
                             N'EXECUTE ANY EXTERNAL ENDPOINT permission granted to database user or role'
                             + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                             @db_name,
                             @error_message,
                             N'Review the error message for details on what went wrong and address any issues with the dynamic SQL execution.');
            END CATCH;
        END;

      /*orphaned database users - authentication_type (SQL Server 2012+) is needed to tell them apart from contained and loginless users*/
      IF ( @safe_for_ppc = 1
           AND @version >= 11
           AND @can_view_all_logins = 1 )
        BEGIN
            SELECT @sql = N'USE ' + @quoted_db_name + N';' + @crlf
                          + N'SELECT 410, 3, ''Insufficient Hardening'', N''Orphaned database user'','
                          + @crlf + N'DB_NAME(), N''In '' + QUOTENAME(DB_NAME()) COLLATE DATABASE_DEFAULT + N'', the user '' + QUOTENAME(dp.[name]) + N'' is mapped to a login that no longer exists on this instance (SID '' + CONVERT(NVARCHAR(100), dp.[sid], 1) + N'').'
                          + @crlf + N'Anyone who can create a login with that SID gets the access that this user has in the database.'','
                          + @crlf + N'N''Review if the user '' + QUOTENAME(dp.[name]) + N'' is still needed. If not, drop it. If it is, map it to an existing login with ALTER USER '' + QUOTENAME(dp.[name]) + N'' WITH LOGIN = [login_name];'''
                          + @crlf + N'FROM sys.database_principals AS dp'
                          + @crlf
                          + N'WHERE dp.[type] IN (''S'', ''U'', ''G'') AND dp.[sid] IS NOT NULL AND dp.[sid] <> 0x00 AND dp.[authentication_type] = 1'
                          + @crlf
                          + N'AND dp.[name] NOT IN (N''dbo'', N''guest'', N''INFORMATION_SCHEMA'', N''sys'')'
                          + @crlf
                          + N'AND NOT EXISTS (SELECT 1 FROM sys.server_principals AS sp WHERE sp.[sid] = dp.[sid]) OPTION (RECOMPILE);';

            BEGIN TRY
                INSERT INTO #Results
                            ([CheckID],
                             [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation])
                EXEC sp_executesql
                  @sql;
            END TRY
            BEGIN CATCH
                SELECT @error_message = ERROR_MESSAGE(),
                       @error_number = ERROR_NUMBER();

                INSERT INTO #Results
                            ([CheckID],
                             [Priority],
                             [Findings Group],
                             [Finding],
                             [Database],
                             [Details],
                             [Recommendation])
                VALUES      (410,
                             50,
                             CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN 'Insufficient Hardening' ELSE 'Check Failed' END,
                             N'Orphaned database user' + CASE WHEN @error_number IN ( 229, 297, 300, 916 ) THEN N' - skipped' ELSE N' - failed' END,
                             @db_name,
                             @error_message,
                             N'Review the error message for details on what went wrong and address any issues with the dynamic SQL execution.');
            END CATCH;
        END;

      FETCH NEXT FROM db_cursor INTO @safe_for_ppc, @db_name;
  END;

CLOSE db_cursor;

DEALLOCATE db_cursor;

/*update for master and msdb*/
UPDATE #Results
SET    [Priority] = 1,
       [Finding] = [Finding] + N' in system database'
WHERE  [Database] IN ( N'master', N'msdb' )
       AND [Finding] IN ( N'db_owner role membership', N'Powerful database role membership', N'Nested roles' );

/*return result*/
SELECT [Priority],
       [Findings Group],
       [Finding],
       [FindingHL],
       [Database],
       [Details],
       [Recommendation],
       [URL]
FROM   #Results
ORDER  BY [Priority] ASC,
          [Id] ASC;

/*cleanup temp tables */
DROP TABLE #Results;

DROP TABLE #Databases;

DROP TABLE #PassCandidates;

DROP TABLE #FoundPasswords;