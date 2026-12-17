-- =====================================================================
-- gen_basedb_prereqs.sql   (v4 - single HTML output)
--
-- Generic generator for everything a SCHEMA-mode Data Pump export does
-- NOT carry, for migrating application schemas to OCI Oracle Base
-- Database Service (VM / BM DB systems, full SYS + OS access).
--
-- Application schemas / roles are detected automatically:
--   dba_users.oracle_maintained = 'N' AND common = 'NO'
--   dba_roles.oracle_maintained = 'N' AND common = 'NO'
--
-- Run on the SOURCE database (19c; in a CDB connect to the PDB) as a
-- DBA user (e.g. SYSTEM):
--
--     sqlplus system@SRCDB @gen_basedb_prereqs.sql
--
-- Output: ONE HTML file  basedb_prereqs_<db>_<yyyymmdd_hh24mi>.html  in the
-- current directory. Open it in a browser: it has an Overview tab plus one
-- tab per output below, each with Copy and Download buttons (Download
-- saves the tab as the file named below, ready to run).
--
-- Tabs (run the .sql files on the TARGET PDB as SYS -
-- sqlplus / as sysdba, ALTER SESSION SET CONTAINER = <pdb>; - in this order):
--
--   00_source_db_info.txt         source DB report: name, version, CDB/PDB, character
--                                 set, time zone, size (allocated / used / free),
--                                 object count per schema and type, invalid objects,
--                                 external dependencies, features in use
--                                 -> use when creating the Base DB system
--   00_impdp_params.txt           schemas= line for the impdp parfile
--
--   ---- BEFORE impdp ----
--   01_tablespaces.sql            permanent + temp tablespaces used by app users
--   02_verify_functions.sql       custom password verify functions (in SYS)
--   03_profiles.sql               custom profiles used by app users
--   04_roles.sql                  custom roles + roles/system privs (grouped per role)
--   05_public_db_links.sql        public DB links (passwords must be filled in)
--
--   ---- impdp the application schemas ----
--
--   ---- AFTER impdp ----
--   06_mkdir_directories.sh       OS commands to create directory paths (oracle user)
--   06_directories.sql            directories (same OS paths) + grants
--   07_sys_object_grants.sql      grants on SYS/Oracle-owned objects
--   08_role_object_grants.sql     grants on APP objects to custom roles (normally in
--                                 the dump; safe to re-run)
--   09_user_grants.sql            role grants, direct system privs, default roles
--                                 (only needed if these failed during impdp)
--   10_public_synonyms.sql        public synonyms pointing at app objects
--   11_contexts.sql               application contexts (CREATE CONTEXT)
--   12_network_acls.sql           host + wallet ACEs (UTL_HTTP/SMTP/TCP)
--
-- Reference only (not part of the run order):
--   roles_full_ddl.sql            COMPLETE DDL per role in one place: CREATE ROLE,
--                                 roles, system privs, object privs, column privs,
--                                 and who the role is granted to.
--                                 Limit to some roles with DEFINE role_filter below.
--
-- Then recompile:  @?/rdbms/admin/utlrp.sql
--
-- SECURITY: the output contains password HASHES of password-protected
-- roles (IDENTIFIED BY VALUES). Store and share the HTML file accordingly.
--
-- Lines starting with "-- REVIEW" are commented out on purpose and need
-- a manual decision. Every generated file uses WHENEVER SQLERROR
-- CONTINUE; check the output for ORA- errors.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Exclusions: non-Oracle-maintained accounts/roles that are NOT apps
-- (DBA personal users, monitoring, GoldenGate, backup tools, ...).
-- Keep '#NONE#' so the list is never empty. Keep each value under
-- ~240 characters (SQL*Plus DEFINE limit).
-- ---------------------------------------------------------------------
DEFINE exclude_users = "'#NONE#'"
DEFINE exclude_roles = "'#NONE#'"
-- Example:
-- DEFINE exclude_users = "'#NONE#','GGADMIN','DBADMIN_RAVI','OEM_MONITOR'"

-- roles_full_ddl.sql only: LIKE pattern for the roles to show.
-- '%' = all roles, with object/column privileges shown as a COUNT per role
-- (keeps the file small). Set a pattern to list every object grant.
DEFINE role_filter = "%"
-- Example:  DEFINE role_filter = "APP_READ%"

-- Tablespace sizing: initial size = used space x this factor (min 1 GB)
DEFINE ts_growth_factor = 1.2

SET ECHO OFF VERIFY OFF FEEDBACK OFF HEADING OFF PAGESIZE 0
SET LINESIZE 32767 TRIMSPOOL ON TRIMOUT ON TAB OFF
SET LONG 2000000 LONGCHUNKSIZE 2000000
SET SERVEROUTPUT OFF

BEGIN
  DBMS_METADATA.SET_TRANSFORM_PARAM(DBMS_METADATA.SESSION_TRANSFORM, 'SQLTERMINATOR', TRUE);
  DBMS_METADATA.SET_TRANSFORM_PARAM(DBMS_METADATA.SESSION_TRANSFORM, 'PRETTY', TRUE);
END;
/

-- ---------------------------------------------------------------------
-- Preview of what was detected (shown on screen)
-- ---------------------------------------------------------------------
PROMPT
PROMPT ===== Application schemas detected =====
SELECT RPAD(username, 31) || ' profile=' || profile ||
       '  default_ts=' || default_tablespace || '  temp_ts=' || temporary_tablespace
FROM   dba_users
WHERE  oracle_maintained = 'N' AND common = 'NO'
AND    username NOT IN (&exclude_users)
ORDER  BY username;

PROMPT
PROMPT ===== Custom roles detected =====
SELECT role
FROM   dba_roles
WHERE  oracle_maintained = 'N' AND common = 'NO'
AND    role NOT IN (&exclude_roles)
ORDER  BY role;

SET TERMOUT OFF

-- =====================================================================
-- Single HTML output: every section below is written into one file
-- as a <script type="text/plain"> block; the page turns them into tabs.
-- =====================================================================
COLUMN out_file NEW_VALUE out_file NOPRINT
SELECT 'basedb_prereqs_' || LOWER(SYS_CONTEXT('USERENV', 'DB_NAME')) || '_' ||
       TO_CHAR(SYSDATE, 'YYYYMMDD_HH24MI') || '.html' out_file
FROM   dual;
SPOOL &out_file

SET DEFINE OFF
SELECT q'~<!DOCTYPE html>~' || CHR(10) ||
       q'~<html lang="en">~' || CHR(10) ||
       q'~<head>~' || CHR(10) ||
       q'~<meta charset="utf-8">~' || CHR(10) ||
       q'~<meta name="viewport" content="width=device-width, initial-scale=1">~' || CHR(10) ||
       q'~<title>Base Database migration prerequisites</title>~' || CHR(10) ||
       q'~<style>~' || CHR(10) ||
       q'~:root{--bg:#f6f7f9;--card:#fff;--ink:#1d2330;--mute:#667085;--line:#e3e6eb;--acc:#2f5bd3;--rv:#fff4d6;--rvb:#e5a100}~' || CHR(10) ||
       q'~*{box-sizing:border-box}~' || CHR(10) ||
       q'~body{margin:0;background:var(--bg);color:var(--ink);font:14px/1.45 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}~' || CHR(10) ||
       q'~header{background:#1d2330;color:#fff;padding:18px 24px}~' || CHR(10) ||
       q'~header h1{margin:0 0 4px;font-size:19px;font-weight:600}~' || CHR(10) ||
       q'~header .meta{color:#c4cad6;font-size:13px}~' || CHR(10) ||
       q'~header .meta b{color:#fff;font-weight:600}~' || CHR(10) ||
       q'~nav{display:flex;flex-wrap:wrap;gap:6px;padding:12px 24px 0;background:var(--bg);position:sticky;top:0;z-index:5;border-bottom:1px solid var(--line)}~' || CHR(10) ||
       q'~nav button{border:1px solid var(--line);border-bottom:none;background:#eef0f4;color:var(--ink);padding:7px 11px;border-radius:7px 7px 0 0;cursor:pointer;font-size:13px;display:flex;align-items:center;gap:6px}~' || CHR(10) ||
       q'~nav button.on{background:var(--card);font-weight:600;box-shadow:0 -2px 0 var(--acc) inset}~' || CHR(10) ||
       q'~nav .dot{width:8px;height:8px;border-radius:50%;display:inline-block}~' || CHR(10) ||
       q'~.badge{background:var(--rvb);color:#fff;border-radius:9px;padding:0 6px;font-size:11px;font-weight:600}~' || CHR(10) ||
       q'~main{padding:18px 24px 40px}~' || CHR(10) ||
       q'~.panel{display:none;background:var(--card);border:1px solid var(--line);border-radius:10px;overflow:hidden}~' || CHR(10) ||
       q'~.panel.on{display:block}~' || CHR(10) ||
       q'~.ph{display:flex;flex-wrap:wrap;align-items:center;gap:10px;padding:14px 16px;border-bottom:1px solid var(--line)}~' || CHR(10) ||
       q'~.ph h2{margin:0;font-size:16px;font-family:ui-monospace,SFMono-Regular,Consolas,monospace}~' || CHR(10) ||
       q'~.ph .desc{color:var(--mute);flex-basis:100%;font-size:13px}~' || CHR(10) ||
       q'~.ph .sp{flex:1}~' || CHR(10) ||
       q'~.tag{font-size:11px;font-weight:600;padding:2px 8px;border-radius:10px;color:#fff}~' || CHR(10) ||
       q'~.btn{border:1px solid var(--line);background:#fff;padding:6px 12px;border-radius:6px;cursor:pointer;font-size:13px}~' || CHR(10) ||
       q'~.btn:hover{border-color:var(--acc);color:var(--acc)}~' || CHR(10) ||
       q'~.stat{color:var(--mute);font-size:12px}~' || CHR(10) ||
       q'~pre{margin:0;padding:12px 0;overflow:auto;font:12.5px/1.5 ui-monospace,SFMono-Regular,Consolas,monospace;max-height:calc(100vh - 230px)}~' || CHR(10) ||
       q'~pre span{display:block;padding:0 16px;white-space:pre}~' || CHR(10) ||
       q'~pre span.cm{color:#6b7280}~' || CHR(10) ||
       q'~pre span.hd{color:var(--acc);font-weight:700}~' || CHR(10) ||
       q'~pre span.rv{background:var(--rv);color:#7a4b00;box-shadow:3px 0 0 var(--rvb) inset}~' || CHR(10) ||
       q'~pre span.er{background:#fde8e8;color:#9b1c1c}~' || CHR(10) ||
       q'~pre.plain{padding:12px 16px;white-space:pre}~' || CHR(10) ||
       q'~.big{margin:12px 16px 0;padding:10px 12px;background:#eef4ff;border:1px solid #c7d7fe;border-radius:8px;font-size:13px}~' || CHR(10) ||
       q'~.rvlist{margin:10px 16px 0;max-height:220px;overflow:auto;border:1px solid var(--rvb);border-radius:8px;font:12px/1.5 ui-monospace,SFMono-Regular,Consolas,monospace}~' || CHR(10) ||
       q'~.rvlist div{padding:2px 10px;background:var(--rv);color:#7a4b00;white-space:pre}~' || CHR(10) ||
       q'~.empty{padding:16px;color:var(--mute)}~' || CHR(10) ||
       q'~table{border-collapse:collapse;width:100%}~'
FROM   dual;
SELECT q'~th,td{text-align:left;padding:9px 14px;border-bottom:1px solid var(--line);font-size:13px;vertical-align:top}~' || CHR(10) ||
       q'~th{background:#f9fafb;color:var(--mute);font-weight:600}~' || CHR(10) ||
       q'~tr.go{cursor:pointer}~' || CHR(10) ||
       q'~tr.go:hover td{background:#f5f8ff}~' || CHR(10) ||
       q'~td.f{font-family:ui-monospace,SFMono-Regular,Consolas,monospace}~' || CHR(10) ||
       q'~.note{padding:12px 16px;color:var(--mute);font-size:13px;border-top:1px solid var(--line)}~' || CHR(10) ||
       q'~</style>~' || CHR(10) ||
       q'~</head>~' || CHR(10) ||
       q'~<body>~'
FROM   dual;
SET DEFINE ON

SELECT '<header><h1>Base Database migration prerequisites</h1><div class="meta">Source database <b>' ||
       (SELECT name FROM v$database) || '</b> | container <b>' || SYS_CONTEXT('USERENV', 'CON_NAME') ||
       '</b> | host <b>' || SYS_CONTEXT('USERENV', 'SERVER_HOST') ||
       '</b> | generated <b>' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') || '</b></div></header>'
FROM   dual;
SET DEFINE OFF
SELECT q'~<nav id="tabs"></nav>~' || CHR(10) ||
       q'~<main id="panels"></main>~'
FROM   dual;
SET DEFINE ON

-- =====================================================================
-- 00  Source database information  (reference for creating the Base DB)
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="1" data-file="00_source_db_info.txt" data-phase="Report" data-desc="Source database information - use these values when creating the Base Database system.">' FROM dual;
SELECT '=====================================================================' || CHR(10) ||
       ' SOURCE DATABASE INFORMATION   generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') || CHR(10) ||
       '=====================================================================' FROM dual;

SELECT CHR(10) || '---- 1. Identity ----' FROM dual;
SELECT RPAD('Database name (DB_NAME)', 46, '.') || ' ' || d.name || CHR(10) ||
       RPAD('DB unique name', 46, '.') || ' ' || d.db_unique_name || CHR(10) ||
       RPAD('DBID', 46, '.') || ' ' || d.dbid || CHR(10) ||
       RPAD('Created', 46, '.') || ' ' || TO_CHAR(d.created, 'YYYY-MM-DD HH24:MI') || CHR(10) ||
       RPAD('Version', 46, '.') || ' ' || i.version_full || CHR(10) ||
       RPAD('Edition (EE / SE2)', 46, '.') || ' ' || i.edition || CHR(10) ||
       RPAD('Platform', 46, '.') || ' ' || d.platform_name || CHR(10) ||
       RPAD('Instance / host', 46, '.') || ' ' || i.instance_name || ' / ' || i.host_name || CHR(10) ||
       RPAD('RAC (cluster_database)', 46, '.') || ' ' || (SELECT value FROM v$parameter WHERE name = 'cluster_database') || CHR(10) ||
       RPAD('Multitenant: is CDB', 46, '.') || ' ' || d.cdb || CHR(10) ||
       RPAD('Current container (CDB$ROOT / PDB name)', 46, '.') || ' ' || SYS_CONTEXT('USERENV', 'CON_NAME') ||
                                    ' (con_id ' || SYS_CONTEXT('USERENV', 'CON_ID') || ')' || CHR(10) ||
       RPAD('Database role / open mode', 46, '.') || ' ' || d.database_role || ' / ' || d.open_mode || CHR(10) ||
       RPAD('Archive log mode', 46, '.') || ' ' || d.log_mode || CHR(10) ||
       RPAD('Force logging / supplemental log (min)', 46, '.') || ' ' || d.force_logging || ' / ' || d.supplemental_log_data_min || CHR(10) ||
       RPAD('Flashback database', 46, '.') || ' ' || d.flashback_on || CHR(10) ||
       RPAD('Instance started', 46, '.') || ' ' || TO_CHAR(i.startup_time, 'YYYY-MM-DD HH24:MI')
FROM   v$database d CROSS JOIN v$instance i;

SELECT CHR(10) || 'PDBs visible from this container:' FROM dual;
SELECT '   ' || RPAD(name, 30) || ' con_id=' || con_id || '  open_mode=' || open_mode ||
       '  total_size=' || ROUND(total_size / 1073741824, 1) || ' GB'
FROM   v$pdbs ORDER BY con_id;

SELECT CHR(10) || '---- 2. Character set, NLS, time zone ----' FROM dual;
SELECT RPAD(parameter, 46, '.') || ' ' || value
FROM   nls_database_parameters
WHERE  parameter IN ('NLS_CHARACTERSET', 'NLS_NCHAR_CHARACTERSET', 'NLS_LANGUAGE',
                     'NLS_TERRITORY', 'NLS_LENGTH_SEMANTICS', 'NLS_DATE_FORMAT',
                     'NLS_NUMERIC_CHARACTERS', 'NLS_SORT', 'NLS_COMP')
ORDER  BY DECODE(parameter, 'NLS_CHARACTERSET', 1, 'NLS_NCHAR_CHARACTERSET', 2, 3), parameter;
SELECT RPAD('Database time zone (DBTIMEZONE)', 46, '.') || ' ' || DBTIMEZONE || CHR(10) ||
       RPAD('Server OS time zone offset (SYSTIMESTAMP)', 46, '.') || ' ' || TO_CHAR(SYSTIMESTAMP, 'TZH:TZM') || CHR(10) ||
       RPAD('Time zone file version', 46, '.') || ' ' || (SELECT MAX(version) FROM v$timezone_file)
FROM   dual;

SELECT CHR(10) || '---- 3. Database size ----' FROM dual;
WITH alloc AS (SELECT SUM(bytes) b FROM dba_data_files),
     used  AS (SELECT SUM(bytes) b FROM dba_segments),
     free  AS (SELECT SUM(bytes) b FROM dba_free_space)
SELECT RPAD('Allocated (datafiles, GB)', 46, '.') || ' ' || TO_CHAR(ROUND(alloc.b / 1073741824, 2), 'FM9999999990.00') || CHR(10) ||
       RPAD('Used (total segment size, GB)', 46, '.') || ' ' || TO_CHAR(ROUND(used.b / 1073741824, 2), 'FM9999999990.00') || CHR(10) ||
       RPAD('Free within allocated (GB)', 46, '.') || ' ' || TO_CHAR(ROUND(NVL(free.b, 0) / 1073741824, 2), 'FM9999999990.00') ||
       '  (' || ROUND(NVL(free.b, 0) * 100 / alloc.b, 1) || '% free)'
FROM   alloc, used, free;

SELECT CHR(10) || '---- 4. Objects per application schema (recycle bin excluded) ----' || CHR(10) ||
       '   ' || RPAD('SCHEMA', 31) || RPAD('OBJECT_TYPE', 26) ||
       LPAD('TOTAL', 9) || LPAD('VALID', 9) || LPAD('INVALID', 9) || CHR(10) ||
       '   ' || RPAD('-', 83, '-') FROM dual;
SELECT CASE
         WHEN GROUPING(owner) = 1 THEN
           '   ' || RPAD('-', 83, '-') || CHR(10) || '   ' || RPAD('ALL APPLICATION SCHEMAS', 57)
         WHEN GROUPING(object_type) = 1 THEN
           '   ' || RPAD(owner, 31) || RPAD('** schema total **', 26)
         ELSE
           '   ' || RPAD(owner, 31) || RPAD(object_type, 26)
       END ||
       LPAD(COUNT(*), 9) ||
       LPAD(SUM(DECODE(status, 'VALID', 1, 0)), 9) ||
       LPAD(SUM(DECODE(status, 'INVALID', 1, 0)), 9) ||
       CASE WHEN GROUPING(object_type) = 1 AND GROUPING(owner) = 0 THEN CHR(10) END
FROM   dba_objects
WHERE  owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
AND    object_name NOT LIKE 'BIN$%'
GROUP  BY ROLLUP(owner, object_type)
ORDER  BY GROUPING(owner), owner, GROUPING(object_type), object_type;

SELECT CHR(10) || '---- 5. Invalid objects in application schemas ----' || CHR(10) ||
       '   ' || RPAD('SCHEMA', 31) || RPAD('OBJECT_TYPE', 26) || RPAD('OBJECT_NAME', 50) || 'LAST_DDL_TIME' || CHR(10) ||
       '   ' || RPAD('-', 123, '-') FROM dual;
SELECT '   ' || RPAD(owner, 31) || RPAD(object_type, 26) || RPAD(object_name, 50) ||
       TO_CHAR(last_ddl_time, 'YYYY-MM-DD HH24:MI')
FROM   dba_objects
WHERE  status = 'INVALID'
AND    owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
AND    object_name NOT LIKE 'BIN$%'
ORDER  BY owner, object_type, object_name;
SELECT '   Total invalid: ' || COUNT(*)
FROM   dba_objects
WHERE  status = 'INVALID'
AND    owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
AND    object_name NOT LIKE 'BIN$%';

SELECT CHR(10) || '---- 6. External dependencies (DB links, mail, HTTP, files, jobs) ----' FROM dual;

SELECT CHR(10) || '6.1 Database links (app owned + PUBLIC): ' || COUNT(*)
FROM   dba_db_links WHERE owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR owner = 'PUBLIC';
SELECT '   ' || RPAD(owner || '.' || db_link, 50) || RPAD(NVL(username, '(connected user)'), 25) ||
       SUBSTR(REPLACE(REPLACE(host, CHR(10), ' '), CHR(13), ' '), 1, 120)
FROM   dba_db_links
WHERE  owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR owner = 'PUBLIC'
ORDER  BY owner, db_link;

SELECT CHR(10) || '6.2 Objects that use DB links - synonyms: ' ||
       (SELECT COUNT(*) FROM dba_synonyms WHERE db_link IS NOT NULL
        AND (owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR (owner = 'PUBLIC' AND table_owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))))) ||
       ', materialized views: ' ||
       (SELECT COUNT(*) FROM dba_mviews WHERE master_link IS NOT NULL AND owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)))
FROM   dual;
SELECT '   SYNONYM  ' || RPAD(owner || '.' || synonym_name, 50) || '-> ' ||
       table_owner || '.' || table_name || '@' || db_link
FROM   dba_synonyms
WHERE  db_link IS NOT NULL
AND   (owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR (owner = 'PUBLIC' AND table_owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))))
ORDER  BY owner, synonym_name;
SELECT '   MVIEW    ' || RPAD(owner || '.' || mview_name, 50) || '-> ' || master_link ||
       '  (refresh ' || refresh_method || ' ' || refresh_mode || ')'
FROM   dba_mviews
WHERE  master_link IS NOT NULL AND owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
ORDER  BY owner, mview_name;

SELECT CHR(10) || '6.3 Code using mail / HTTP / network / file packages: ' ||
       (SELECT COUNT(DISTINCT owner || '.' || type || '.' || name)
        FROM   dba_dependencies
        WHERE  referenced_name IN ('UTL_SMTP', 'UTL_MAIL', 'APEX_MAIL', 'UTL_HTTP', 'HTTPURITYPE', 'APEX_WEB_SERVICE', 'DBMS_CLOUD', 'UTL_TCP', 'UTL_INADDR', 'DBMS_LDAP', 'UTL_FILE', 'DBMS_PIPE')
        AND    owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))) || CHR(10) ||
       '    smtp_out_server = ' || NVL((SELECT value FROM v$parameter WHERE name = 'smtp_out_server'), '(not set)')
FROM   dual;
SELECT '   ' || RPAD(owner || '.' || name, 60) || RPAD(type, 16) || 'uses: ' ||
       LISTAGG(referenced_name, ', ') WITHIN GROUP (ORDER BY referenced_name)
FROM  (SELECT DISTINCT owner, name, type, referenced_name
       FROM   dba_dependencies
       WHERE  referenced_name IN ('UTL_SMTP', 'UTL_MAIL', 'APEX_MAIL', 'UTL_HTTP', 'HTTPURITYPE', 'APEX_WEB_SERVICE', 'DBMS_CLOUD', 'UTL_TCP', 'UTL_INADDR', 'DBMS_LDAP', 'UTL_FILE', 'DBMS_PIPE')
       AND    owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)))
GROUP  BY owner, name, type
ORDER  BY owner, name, type;

SELECT CHR(10) || '6.4 Network ACLs - hosts the app may connect to (SMTP / HTTP / TCP): ' || COUNT(*)
FROM  (SELECT DISTINCT host, lower_port, upper_port, principal
       FROM   dba_host_aces
       WHERE  principal IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR principal IN (SELECT role FROM dba_roles WHERE oracle_maintained = 'N' AND common = 'NO' AND role NOT IN (&exclude_roles)));
SELECT '   ' || RPAD(host, 45) ||
       RPAD(NVL2(lower_port, 'ports ' || lower_port || '-' || upper_port, 'all ports'), 20) ||
       RPAD(principal, 31) ||
       LISTAGG(LOWER(privilege), ',') WITHIN GROUP (ORDER BY privilege)
FROM   dba_host_aces
WHERE  grant_type = 'GRANT'
AND   (principal IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR principal IN (SELECT role FROM dba_roles WHERE oracle_maintained = 'N' AND common = 'NO' AND role NOT IN (&exclude_roles)))
GROUP  BY host, lower_port, upper_port, principal
ORDER  BY host, principal;
SELECT '   WALLET ' || RPAD(wallet_path, 60) || RPAD(principal, 31) ||
       LISTAGG(LOWER(privilege), ',') WITHIN GROUP (ORDER BY privilege)
FROM   dba_wallet_aces
WHERE  grant_type = 'GRANT'
AND   (principal IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR principal IN (SELECT role FROM dba_roles WHERE oracle_maintained = 'N' AND common = 'NO' AND role NOT IN (&exclude_roles)))
GROUP  BY wallet_path, principal
ORDER  BY wallet_path, principal;

SELECT CHR(10) || '6.5 Directories used by the app: ' || COUNT(DISTINCT table_name)
FROM   dba_tab_privs
WHERE  type = 'DIRECTORY'
AND   (grantee IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR grantee IN (SELECT role FROM dba_roles WHERE oracle_maintained = 'N' AND common = 'NO' AND role NOT IN (&exclude_roles)));
SELECT '   ' || RPAD(d.directory_name, 31) || RPAD(d.directory_path, 70) || 'granted to: ' ||
       LISTAGG(p.grantee || '(' || p.privilege || ')', ', ') WITHIN GROUP (ORDER BY p.grantee, p.privilege)
FROM   dba_directories d
       JOIN (SELECT DISTINCT table_name, grantee, privilege   -- one row per grant, not per grantor
             FROM   dba_tab_privs
             WHERE  type = 'DIRECTORY'
             AND   (grantee IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)) OR grantee IN (SELECT role FROM dba_roles WHERE oracle_maintained = 'N' AND common = 'NO' AND role NOT IN (&exclude_roles)))) p
         ON p.table_name = d.directory_name
GROUP  BY d.directory_name, d.directory_path
ORDER  BY d.directory_name;

SELECT CHR(10) || '6.6 External tables: ' || COUNT(*)
FROM   dba_external_tables WHERE owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users));
SELECT '   ' || RPAD(owner || '.' || table_name, 60) || RPAD(type_name, 20) ||
       'directory: ' || default_directory_name
FROM   dba_external_tables
WHERE  owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
ORDER  BY owner, table_name;

SELECT CHR(10) || '6.7 External C libraries: ' ||
       (SELECT COUNT(*) FROM dba_libraries WHERE owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))) ||
       '    Java objects: ' ||
       (SELECT COUNT(*) FROM dba_objects WHERE object_type LIKE 'JAVA%' AND owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users)))
FROM   dual;
SELECT '   LIBRARY ' || RPAD(owner || '.' || library_name, 50) || NVL(file_spec, '(no file spec)')
FROM   dba_libraries
WHERE  owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
ORDER  BY owner, library_name;

SELECT CHR(10) || '6.8 Scheduler jobs: ' || COUNT(*) ||
       '  (enabled ' || NVL(SUM(DECODE(enabled, 'TRUE', 1, 0)), 0) ||
       ', OS/external ' || NVL(SUM(CASE WHEN job_type IN ('EXECUTABLE', 'EXTERNAL_SCRIPT') THEN 1 ELSE 0 END), 0) || ')'
FROM   dba_scheduler_jobs WHERE owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users));
SELECT '   ' || RPAD(owner || '.' || job_name, 50) || RPAD(NVL(job_type, '(program)'), 18) ||
       RPAD(DECODE(enabled, 'TRUE', 'ENABLED', 'DISABLED'), 10) ||
       SUBSTR(NVL(repeat_interval, NVL(schedule_name, '(one-off / event)')), 1, 60)
FROM   dba_scheduler_jobs
WHERE  owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
ORDER  BY owner, job_name;
SELECT '   Legacy DBMS_JOB ' || RPAD('#' || job || ' ' || schema_user, 32) ||
       RPAD(DECODE(broken, 'Y', 'BROKEN', 'ACTIVE'), 10) ||
       RPAD(SUBSTR(NVL(interval, '-'), 1, 40), 42) || SUBSTR(REPLACE(what, CHR(10), ' '), 1, 60)
FROM   dba_jobs
WHERE  schema_user IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
ORDER  BY job;

SELECT CHR(10) || '6.9 Scheduler credentials: ' || COUNT(*)
FROM   dba_scheduler_credentials WHERE owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users));
SELECT '   ' || RPAD(owner || '.' || credential_name, 50) || 'user: ' || username
FROM   dba_scheduler_credentials
WHERE  owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
ORDER  BY owner, credential_name;

SELECT CHR(10) || '---- 7. Database features currently in use ----' FROM dual;
SELECT '   ' || RPAD(name, 60) || ' last used ' || TO_CHAR(last_used, 'YYYY-MM-DD')
FROM  (SELECT name, MAX(last_usage_date) last_used
       FROM   dba_feature_usage_statistics
       WHERE  currently_used = 'TRUE'
       GROUP  BY name)
ORDER  BY name;

SELECT CHR(10) || '---- 8. Values to use when creating the Base Database ----' FROM dual;
SELECT RPAD('Database version (DB system image)', 46, '.') || ' ' || 'source ' || (SELECT version_full FROM v$instance) || ' -> 19c, same or newer RU' || CHR(10) ||
       RPAD('Edition (source)', 46, '.') || ' ' || (SELECT edition FROM v$instance) || '  -> choose EE / EE-HP / EE-EP / SE2 to cover section 7' || CHR(10) ||
       RPAD('Database name (DB_NAME)', 46, '.') || ' ' || (SELECT name FROM v$database) || CHR(10) ||
       RPAD('Multitenant: is CDB / PDB name', 46, '.') || ' ' || (SELECT cdb FROM v$database) || ' / ' || SYS_CONTEXT('USERENV', 'CON_NAME') || CHR(10) ||
       RPAD('Character set (keep same as source)', 46, '.') || ' ' || (SELECT value FROM nls_database_parameters WHERE parameter = 'NLS_CHARACTERSET') || CHR(10) ||
       RPAD('National character set', 46, '.') || ' ' || (SELECT value FROM nls_database_parameters WHERE parameter = 'NLS_NCHAR_CHARACTERSET') || CHR(10) ||
       RPAD('db_block_size', 46, '.') || ' ' || (SELECT value FROM v$parameter WHERE name = 'db_block_size') || CHR(10) ||
       RPAD('compatible', 46, '.') || ' ' || (SELECT value FROM v$parameter WHERE name = 'compatible') || CHR(10) ||
       RPAD('Data storage: allocated on source', 46, '.') || ' ' || (SELECT CEIL(SUM(bytes) / 1073741824) FROM dba_data_files) || ' GB' || CHR(10) ||
       RPAD('Data storage: total used x 1.3', 46, '.') || ' ' || (SELECT CEIL(SUM(bytes) * 1.3 / 1073741824) FROM dba_segments) || ' GB' || CHR(10) ||
       RPAD('Time zone: DBTIMEZONE / server OS', 46, '.') || ' ' || DBTIMEZONE || ' / ' || TO_CHAR(SYSTIMESTAMP, 'TZH:TZM')
FROM   dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 00  impdp parfile line (tablespaces are pre-created by 01, so no
--     remap_tablespace is needed)
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="2" data-file="00_impdp_params.txt" data-phase="impdp" data-desc="schemas= line for the impdp parfile. Tablespaces are pre-created by 01, so no remap is needed.">' FROM dual;
SELECT 'schemas=' || LISTAGG(username, ',') WITHIN GROUP (ORDER BY username)
FROM   dba_users
WHERE  oracle_maintained = 'N' AND common = 'NO'
AND    username NOT IN (&exclude_users);
SELECT '</script>' FROM dual;

-- =====================================================================
-- 01  Tablespaces  (BEFORE impdp)
--     A missing default tablespace makes CREATE USER fail, and missing
--     segment tablespaces make tables/indexes fail.
--     Uses Oracle Managed Files (db_create_file_dest is set on OCI Base
--     DB systems). Tablespaces are created as normal (smallfile)
--     tablespaces: the first datafile is created with the tablespace and
--     further datafiles are added until the required size is reached.
--     Each datafile stays below the smallfile limit (4M blocks, ~32 GB
--     at 8K) and autoextends to that limit (MAXSIZE UNLIMITED).
--     Tablespaces are TDE-encrypted automatically on OCI.
--     Non-default block sizes need db_Nk_cache_size -> REVIEW.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="3" data-file="01_tablespaces.sql" data-phase="Before impdp" data-desc="Permanent and temporary tablespaces used by the application (smallfile, OMF).">' FROM dual;
SELECT '-- 01_tablespaces.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       '-- Requires db_create_file_dest (OMF). Check: SHOW PARAMETER db_create_file_dest' || CHR(10) ||
       'SPOOL 01_tablespaces.log' || CHR(10) ||
       'PROMPT Running 01_tablespaces.sql - output is written to 01_tablespaces.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' || CHR(10) ||
       CHR(10) || '-- ---- Permanent tablespaces ----' FROM dual;

WITH app_users AS (
       SELECT username FROM dba_users
       WHERE  oracle_maintained = 'N' AND common = 'NO'
       AND    username NOT IN (&exclude_users)),
     app_ts AS (
       SELECT default_tablespace tablespace_name FROM dba_users
       WHERE  username IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_ts_quotas
             WHERE username IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_segments
             WHERE owner IN (SELECT username FROM app_users)
       -- objects without segments (deferred segment creation, empty
       -- partitions) and partition default tablespaces
       UNION SELECT tablespace_name FROM dba_tables
             WHERE owner IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_indexes
             WHERE owner IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_lobs
             WHERE owner IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_tab_partitions
             WHERE table_owner IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_tab_subpartitions
             WHERE table_owner IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_ind_partitions
             WHERE index_owner IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_ind_subpartitions
             WHERE index_owner IN (SELECT username FROM app_users)
       UNION SELECT tablespace_name FROM dba_lob_partitions
             WHERE table_owner IN (SELECT username FROM app_users)
       UNION SELECT def_tablespace_name FROM dba_part_tables
             WHERE owner IN (SELECT username FROM app_users)
       UNION SELECT def_tablespace_name FROM dba_part_indexes
             WHERE owner IN (SELECT username FROM app_users)
       UNION SELECT def_tablespace_name FROM dba_part_lobs
             WHERE table_owner IN (SELECT username FROM app_users)),
     used AS (
       -- only segments of the migrated schemas (tablespace may be shared)
       SELECT tablespace_name, SUM(bytes) bytes
       FROM   dba_segments
       WHERE  owner IN (SELECT username FROM app_users)
       GROUP  BY tablespace_name),
     blk AS (
       SELECT TO_NUMBER(value) db_block_size FROM v$parameter WHERE name = 'db_block_size'),
     ts AS (
       -- total_gb : size to create (app used x growth factor, min 1 GB)
       -- chunk_gb : max size of one datafile, 1 GB below the smallfile
       --            limit of 4,194,303 blocks (30 GB at 8K block size)
       -- n_files  : number of datafiles needed
       SELECT t.tablespace_name, t.bigfile, t.block_size, t.encrypted,
              t.allocation_type, t.next_extent, t.segment_space_management,
              b.db_block_size,
              NVL(u.bytes, 0) used_bytes,
              GREATEST(1, CEIL(NVL(u.bytes, 0) * &ts_growth_factor / 1073741824)) total_gb,
              GREATEST(1, FLOOR(4194303 * t.block_size / 1073741824) - 1)       chunk_gb
       FROM   dba_tablespaces t
              CROSS JOIN blk b
              LEFT JOIN used u ON u.tablespace_name = t.tablespace_name
       WHERE  t.tablespace_name IN (SELECT tablespace_name FROM app_ts)
       AND    t.contents = 'PERMANENT'
       AND    t.tablespace_name NOT IN ('SYSTEM', 'SYSAUX', 'USERS')),
     ts2 AS (
       SELECT ts.*, CEIL(total_gb / chunk_gb) n_files FROM ts),
     gen AS (
       SELECT LEVEL file_no FROM dual CONNECT BY LEVEL <= 1000)
SELECT line
FROM (
  -- first datafile: CREATE TABLESPACE
  SELECT x.tablespace_name, 1 file_no,
         CHR(10) ||
         '-- source: ' || x.tablespace_name ||
         ' bigfile=' || x.bigfile ||
         ' block=' || x.block_size ||
         ' used=' || ROUND(x.used_bytes / 1073741824, 1) || 'G' ||
         ' create=' || x.total_gb || 'G in ' || x.n_files || ' datafile(s)' ||
         DECODE(x.encrypted, 'YES', ' encrypted=YES') || CHR(10) ||
         CASE WHEN x.block_size <> x.db_block_size
              THEN '-- REVIEW (non-default block size, set db_' || x.block_size / 1024 ||
                   'k_cache_size first): '
         END ||
         'CREATE TABLESPACE "' || x.tablespace_name || '" DATAFILE SIZE ' ||
         LEAST(x.total_gb, x.chunk_gb) ||
         'G AUTOEXTEND ON NEXT 1G MAXSIZE UNLIMITED' ||
         CASE WHEN x.block_size <> x.db_block_size THEN ' BLOCKSIZE ' || x.block_size END ||
         ' EXTENT MANAGEMENT LOCAL ' ||
         CASE WHEN x.allocation_type = 'UNIFORM'
              THEN 'UNIFORM SIZE ' || x.next_extent
              ELSE 'AUTOALLOCATE'
         END ||
         ' SEGMENT SPACE MANAGEMENT ' || x.segment_space_management || ';' line
  FROM   ts2 x
  UNION ALL
  -- additional datafiles: ALTER TABLESPACE ... ADD DATAFILE
  SELECT x.tablespace_name, g.file_no,
         CASE WHEN x.block_size <> x.db_block_size THEN '-- REVIEW: ' END ||
         'ALTER TABLESPACE "' || x.tablespace_name || '" ADD DATAFILE SIZE ' ||
         CASE WHEN g.file_no = x.n_files
              THEN x.total_gb - x.chunk_gb * (x.n_files - 1)   -- last file: remainder
              ELSE x.chunk_gb
         END ||
         'G AUTOEXTEND ON NEXT 1G MAXSIZE UNLIMITED;' line
  FROM   ts2 x
         JOIN gen g ON g.file_no BETWEEN 2 AND x.n_files
)
ORDER BY tablespace_name, file_no;

SELECT CHR(10) ||
       '-- REVIEW USERS: app segments on source = ' ||
       ROUND(NVL(SUM(bytes), 0) / 1073741824, 1) || 'G. USERS already exists on the' || CHR(10) ||
       '--   target; check its free space / datafiles before impdp:' || CHR(10) ||
       '--   SELECT file_name, bytes/1073741824 gb, maxbytes/1073741824 max_gb, autoextensible' || CHR(10) ||
       '--   FROM dba_data_files WHERE tablespace_name = ''USERS'';'
FROM   dba_segments
WHERE  tablespace_name = 'USERS'
AND    owner IN (SELECT username FROM dba_users
                 WHERE  oracle_maintained = 'N' AND common = 'NO'
                 AND    username NOT IN (&exclude_users))
HAVING SUM(bytes) > 0;

SELECT CHR(10) || '-- ---- Temporary tablespaces ----' FROM dual;

SELECT 'CREATE TEMPORARY TABLESPACE "' || t.tablespace_name ||
       '" TEMPFILE SIZE 10G AUTOEXTEND ON NEXT 1G MAXSIZE UNLIMITED;'
FROM   dba_tablespaces t
WHERE  t.contents = 'TEMPORARY'
AND    t.tablespace_name <> 'TEMP'
AND    t.tablespace_name IN (SELECT temporary_tablespace FROM dba_users
                             WHERE  oracle_maintained = 'N' AND common = 'NO'
                             AND    username NOT IN (&exclude_users))
ORDER  BY t.tablespace_name;

-- users whose temporary tablespace is a tablespace GROUP
SELECT '-- REVIEW temp tablespace group "' || g.group_name || '" (member: ' ||
       g.tablespace_name || ') - create the member temp tablespace(s), then:' || CHR(10) ||
       'ALTER TABLESPACE "' || g.tablespace_name || '" TABLESPACE GROUP "' || g.group_name || '";'
FROM   dba_tablespace_groups g
WHERE  g.group_name IN (SELECT temporary_tablespace FROM dba_users
                        WHERE  oracle_maintained = 'N' AND common = 'NO'
                        AND    username NOT IN (&exclude_users))
ORDER  BY g.group_name, g.tablespace_name;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 01_tablespaces.sql - check 01_tablespaces.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 02  Custom password verify functions  (BEFORE impdp, run as SYS)
--     Must exist in SYS before the profiles that reference them.
--     Oracle-supplied ones (ORA12C_*) are skipped; if missing on the
--     target, run @?/rdbms/admin/utlpwdmg.sql. If a custom function calls
--     other custom SYS helpers, add those too.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="4" data-file="02_verify_functions.sql" data-phase="Before impdp" data-desc="Custom password verify functions. Run as SYS before the profiles.">' FROM dual;
SELECT '-- 02_verify_functions.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       '-- Run as SYS in the target PDB' || CHR(10) ||
       'SPOOL 02_verify_functions.log' || CHR(10) ||
       'PROMPT Running 02_verify_functions.sql - output is written to 02_verify_functions.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

SELECT DBMS_METADATA.GET_DDL('FUNCTION', f.object_name, f.owner)
FROM   dba_objects f
WHERE  f.object_type = 'FUNCTION'
AND    f.owner = 'SYS'
AND    f.object_name IN (
         SELECT p.limit FROM dba_profiles p
         WHERE  p.resource_name = 'PASSWORD_VERIFY_FUNCTION'
         AND    p.limit NOT IN ('NULL', 'DEFAULT', 'ORA12C_VERIFY_FUNCTION',
                                'ORA12C_STRONG_VERIFY_FUNCTION',
                                'ORA12C_STIG_VERIFY_FUNCTION', 'VERIFY_FUNCTION_11G',
                                'VERIFY_FUNCTION')
         AND    p.profile IN (SELECT profile FROM dba_users
                              WHERE  oracle_maintained = 'N' AND common = 'NO'
                              AND    username NOT IN (&exclude_users)))
ORDER  BY f.object_name;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 02_verify_functions.sql - check 02_verify_functions.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 03  Profiles  (BEFORE impdp)
--     A missing profile makes CREATE USER fail and the whole schema
--     import with it. Only non-DEFAULT limits are set.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="5" data-file="03_profiles.sql" data-phase="Before impdp" data-desc="Custom profiles used by the application users.">' FROM dual;
SELECT '-- 03_profiles.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 03_profiles.log' || CHR(10) ||
       'PROMPT Running 03_profiles.sql - output is written to 03_profiles.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

SELECT 'CREATE PROFILE "' || profile || '" LIMIT SESSIONS_PER_USER DEFAULT;'
FROM  (SELECT DISTINCT p.profile
       FROM   dba_profiles p
       WHERE  p.common = 'NO'
       AND    p.profile NOT IN ('DEFAULT', 'ORA_STIG_PROFILE', 'ORA_CIS_PROFILE',
                                'ORA_PROTECTED_PROFILE')
       AND    p.profile IN (SELECT profile FROM dba_users
                            WHERE  oracle_maintained = 'N' AND common = 'NO'
                            AND    username NOT IN (&exclude_users)))
ORDER  BY profile;

SELECT 'ALTER PROFILE "' || p.profile || '" LIMIT ' || p.resource_name || ' ' || p.limit || ';'
FROM   dba_profiles p
WHERE  p.common = 'NO'
AND    p.limit <> 'DEFAULT'
AND    p.profile NOT IN ('DEFAULT', 'ORA_STIG_PROFILE', 'ORA_CIS_PROFILE',
                         'ORA_PROTECTED_PROFILE')
AND    p.profile IN (SELECT profile FROM dba_users
                     WHERE  oracle_maintained = 'N' AND common = 'NO'
                     AND    username NOT IN (&exclude_users))
ORDER  BY p.profile, p.resource_type, p.resource_name;

SELECT CHR(10) || '-- Note: DEFAULT profile limits on the target are NOT changed.' || CHR(10) ||
       '-- If app users use DEFAULT, compare: SELECT * FROM dba_profiles WHERE profile=''DEFAULT'';'
FROM dual;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 03_profiles.sql - check 03_profiles.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 04  Roles and their privileges  (BEFORE impdp)
--     CREATE ROLE is built from DBA_ROLES (DBMS_METADATA.GET_DDL('ROLE')
--     returns only the CREATE ROLE line, without any privileges).
--     Section 1 creates every role first, so role-to-role grants in
--     section 2 never fail on a role that does not exist yet.
--     Object privileges: 07 (Oracle-owned objects) and 08 (app objects),
--     both after impdp, because the objects must exist first.
--     Complete DDL per role in one place: roles_full_ddl.sql.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="6" data-file="04_roles.sql" data-phase="Before impdp" data-desc="Custom roles, roles granted to them and their system privileges (grouped per role).">' FROM dual;
SELECT '-- 04_roles.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 04_roles.log' || CHR(10) ||
       'PROMPT Running 04_roles.sql - output is written to 04_roles.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' || CHR(10) ||
       CHR(10) || '-- ---- 1. Create roles ----' FROM dual;

SELECT CASE r.authentication_type
         WHEN 'APPLICATION' THEN
           'CREATE ROLE "' || r.role || '" IDENTIFIED USING "' || a.schema || '"."' || a.package || '";'
         WHEN 'PASSWORD' THEN
           -- same password: hash copied from the source with DBMS_METADATA
           RTRIM(TRIM(REPLACE(REPLACE(DBMS_LOB.SUBSTR(DBMS_METADATA.GET_DDL('ROLE', r.role), 4000, 1),
                CHR(10), ' '), CHR(13), ' ')), ';') || ';' || CHR(10) ||
           '-- password role: hash copied from source, the password stays the same'
         WHEN 'EXTERNAL' THEN
           'CREATE ROLE "' || r.role || '" IDENTIFIED EXTERNALLY;'
         WHEN 'GLOBAL' THEN
           'CREATE ROLE "' || r.role || '" IDENTIFIED GLOBALLY;' || CHR(10) ||
           '-- REVIEW (global role - needs the same directory / IAM integration on the target)'
         ELSE
           'CREATE ROLE "' || r.role || '";'
       END
FROM   dba_roles r
       LEFT JOIN dba_application_roles a ON a.role = r.role
WHERE  r.oracle_maintained = 'N' AND r.common = 'NO'
AND    r.role NOT IN (&exclude_roles)
ORDER  BY r.role;

SELECT CHR(10) || '-- ---- 2. Privileges per role: roles granted + system privileges ----' FROM dual;

WITH app_roles AS (SELECT role FROM dba_roles WHERE oracle_maintained = 'N' AND common = 'NO' AND role NOT IN (&exclude_roles))
SELECT line
FROM (
  SELECT r.role grp, 0 seq, ' ' k,
         CHR(10) || '-- ROLE "' || r.role || '"' line
  FROM   app_roles r
  UNION ALL
  SELECT rp.grantee, 1, rp.granted_role,
       'GRANT "' || rp.granted_role || '" TO "' || rp.grantee || '"' ||
       DECODE(rp.admin_option, 'YES', ' WITH ADMIN OPTION') || ';'
  FROM   dba_role_privs rp
  WHERE  rp.grantee IN (SELECT role FROM app_roles)
  UNION ALL
  SELECT sp.grantee, 2, sp.privilege,
       'GRANT ' || sp.privilege || ' TO "' || sp.grantee || '"' ||
       DECODE(sp.admin_option, 'YES', ' WITH ADMIN OPTION') || ';'
  FROM   dba_sys_privs sp
  WHERE  sp.grantee IN (SELECT role FROM app_roles)
)
ORDER BY grp, seq, k;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 04_roles.sql - check 04_roles.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 05  Public database links  (BEFORE impdp, so views/synonyms over
--     links compile). Owned by PUBLIC -> never in a schema dump.
--     Passwords cannot be extracted: fill in <password>, then uncomment.
--     Private DB links of app schemas come from the schema dump.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="7" data-file="05_public_db_links.sql" data-phase="Before impdp" data-desc="Public database links. Fill in the passwords before running.">' FROM dual;
SELECT '-- 05_public_db_links.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 05_public_db_links.log' || CHR(10) ||
       'PROMPT Running 05_public_db_links.sql - output is written to 05_public_db_links.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

SELECT CASE WHEN l.username IS NOT NULL
            THEN '-- REVIEW (fill in password): '
       END ||
       'CREATE PUBLIC DATABASE LINK "' || l.db_link || '"' ||
       CASE WHEN l.username IS NOT NULL
            THEN ' CONNECT TO "' || l.username || '" IDENTIFIED BY "<password>"'
       END ||
       ' USING ''' || REPLACE(l.host, '''', '''''') || ''';'
FROM   dba_db_links l
WHERE  l.owner = 'PUBLIC'
ORDER  BY l.db_link;

SELECT CHR(10) || '-- Check that every USING host/TNS alias resolves from the new DB host.' FROM dual;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 05_public_db_links.sql - check 05_public_db_links.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 06  Directories  (AFTER impdp)
--     Same paths as the source. Create the OS folders first with
--     06_mkdir_directories.sh. Windows paths (Azure/AWS Windows VMs)
--     must be remapped to Linux paths -> REVIEW.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="9" data-file="06_directories.sql" data-phase="After impdp" data-desc="Directories with the same OS paths as the source, plus grants.">' FROM dual;
SELECT '-- 06_directories.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 06_directories.log' || CHR(10) ||
       'PROMPT Running 06_directories.sql - output is written to 06_directories.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

SELECT CASE WHEN d.directory_path LIKE '%\%' OR d.directory_path LIKE '_:%'
            THEN '-- REVIEW (Windows path, remap to a Linux path): '
       END ||
       'CREATE OR REPLACE DIRECTORY "' || d.directory_name || '" AS ''' ||
       d.directory_path || ''';'
FROM   dba_directories d
WHERE  d.directory_name <> 'DATA_PUMP_DIR'
AND    d.directory_name IN (
         SELECT tp.table_name FROM dba_tab_privs tp
         WHERE  tp.type = 'DIRECTORY'
         AND   (tp.grantee IN (SELECT username FROM dba_users
                               WHERE  oracle_maintained = 'N' AND common = 'NO'
                               AND    username NOT IN (&exclude_users))
             OR tp.grantee IN (SELECT role FROM dba_roles
                               WHERE  oracle_maintained = 'N' AND common = 'NO'
                               AND    role NOT IN (&exclude_roles))))
ORDER  BY d.directory_name;

SELECT CHR(10) || '-- ---- Directory grants ----' FROM dual;

SELECT 'GRANT ' || tp.privilege || ' ON DIRECTORY "' || tp.table_name ||
       '" TO "' || tp.grantee || '"' ||
       DECODE(tp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
FROM   dba_tab_privs tp
WHERE  tp.table_name NOT LIKE 'BIN$%'
AND    tp.type = 'DIRECTORY'
AND   (tp.grantee IN (SELECT username FROM dba_users
                      WHERE  oracle_maintained = 'N' AND common = 'NO'
                      AND    username NOT IN (&exclude_users))
    OR tp.grantee IN (SELECT role FROM dba_roles
                      WHERE  oracle_maintained = 'N' AND common = 'NO'
                      AND    role NOT IN (&exclude_roles)))
ORDER  BY tp.table_name, tp.grantee, tp.privilege;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 06_directories.sql - check 06_directories.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

SELECT '<script type="text/plain" class="sec" data-order="8" data-file="06_mkdir_directories.sh" data-phase="After impdp" data-desc="OS commands: create the directory paths on the DB host as the oracle user, before 06_directories.sql.">' FROM dual;
SELECT '#!/bin/bash' || CHR(10) ||
       '# Run as the oracle OS user on the target DB host (each node if RAC).' || CHR(10) ||
       '# Lines starting with "# REVIEW" are Windows paths - remap them.'
FROM dual;

SELECT CASE WHEN d.directory_path LIKE '%\%' OR d.directory_path LIKE '_:%'
            THEN '# REVIEW (Windows path): mkdir -p "' || d.directory_path || '"'
            ELSE 'mkdir -p "' || d.directory_path || '"' || CHR(10) ||
                 'chmod 750 "' || d.directory_path || '"'
       END
FROM   dba_directories d
WHERE  d.directory_name <> 'DATA_PUMP_DIR'
AND    d.directory_name IN (
         SELECT tp.table_name FROM dba_tab_privs tp
         WHERE  tp.type = 'DIRECTORY'
         AND   (tp.grantee IN (SELECT username FROM dba_users
                               WHERE  oracle_maintained = 'N' AND common = 'NO'
                               AND    username NOT IN (&exclude_users))
             OR tp.grantee IN (SELECT role FROM dba_roles
                               WHERE  oracle_maintained = 'N' AND common = 'NO'
                               AND    role NOT IN (&exclude_roles))))
ORDER  BY d.directory_path;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 07  Grants on SYS / Oracle-owned objects  (AFTER impdp, run as SYS)
--     e.g. EXECUTE ON DBMS_LOCK, SELECT ON V_$SESSION, EXECUTE ON UTL_FILE.
--     Not in a schema-mode dump; main cause of invalid PL/SQL after import.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="10" data-file="07_sys_object_grants.sql" data-phase="After impdp" data-desc="Grants on SYS / Oracle-owned objects to application users and roles. Run as SYS.">' FROM dual;
SELECT '-- 07_sys_object_grants.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       '-- Run as SYS so every grant is possible' || CHR(10) ||
       'SPOOL 07_sys_object_grants.log' || CHR(10) ||
       'PROMPT Running 07_sys_object_grants.sql - output is written to 07_sys_object_grants.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

SELECT CASE
         -- editions: GRANT USE ON EDITION x
         WHEN tp.type = 'EDITION' THEN
           'GRANT ' || tp.privilege || ' ON EDITION "' || tp.table_name ||
           '" TO "' || tp.grantee || '";'
         -- AQ queues: ENQUEUE/DEQUEUE are granted through DBMS_AQADM
         WHEN tp.type = 'QUEUE' THEN
           'BEGIN DBMS_AQADM.GRANT_QUEUE_PRIVILEGE(privilege => ''' || tp.privilege ||
           ''', queue_name => ''' || tp.owner || '.' || tp.table_name ||
           ''', grantee => ''' || tp.grantee || ''', grant_option => ' ||
           DECODE(tp.grantable, 'YES', 'TRUE', 'FALSE') || '); END;' || CHR(10) || '/'
         ELSE
           'GRANT ' || tp.privilege || ' ON "' || tp.owner || '"."' || tp.table_name ||
           '" TO "' || tp.grantee || '"' ||
           DECODE(tp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
       END
FROM   dba_tab_privs tp
WHERE  tp.table_name NOT LIKE 'BIN$%'
AND    tp.type NOT IN ('DIRECTORY', 'USER')
AND    tp.owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'Y')
AND   (tp.grantee IN (SELECT username FROM dba_users
                      WHERE  oracle_maintained = 'N' AND common = 'NO'
                      AND    username NOT IN (&exclude_users))
    OR tp.grantee IN (SELECT role FROM dba_roles
                      WHERE  oracle_maintained = 'N' AND common = 'NO'
                      AND    role NOT IN (&exclude_roles)))
ORDER  BY tp.grantee, tp.owner, tp.table_name, tp.privilege;

SELECT CHR(10) || '-- ---- Column-level grants on Oracle-owned objects ----' FROM dual;

SELECT 'GRANT ' || cp.privilege || ' ("' || cp.column_name || '") ON "' ||
       cp.owner || '"."' || cp.table_name || '" TO "' || cp.grantee || '"' ||
       DECODE(cp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
FROM   dba_col_privs cp
WHERE  cp.table_name NOT LIKE 'BIN$%'
AND    cp.owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'Y')
AND   (cp.grantee IN (SELECT username FROM dba_users
                      WHERE  oracle_maintained = 'N' AND common = 'NO'
                      AND    username NOT IN (&exclude_users))
    OR cp.grantee IN (SELECT role FROM dba_roles
                      WHERE  oracle_maintained = 'N' AND common = 'NO'
                      AND    role NOT IN (&exclude_roles)))
ORDER  BY cp.grantee, cp.owner, cp.table_name, cp.column_name;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 07_sys_object_grants.sql - check 07_sys_object_grants.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 08  Object grants on APP objects to custom roles  (AFTER impdp)
--     These normally come in with the schema dump (OBJECT_GRANT). If they
--     failed (role did not exist at import time) or you are unsure, run
--     this file: re-granting an existing privilege is harmless.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="11" data-file="08_role_object_grants.sql" data-phase="After impdp" data-desc="Grants on application objects to custom roles (normally in the dump; safe to re-run).">' FROM dual;
SELECT '-- 08_role_object_grants.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 08_role_object_grants.log' || CHR(10) ||
       'PROMPT Running 08_role_object_grants.sql - output is written to 08_role_object_grants.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

SELECT CASE
         WHEN tp.type = 'EDITION' THEN
           'GRANT ' || tp.privilege || ' ON EDITION "' || tp.table_name ||
           '" TO "' || tp.grantee || '";'
         WHEN tp.type = 'QUEUE' THEN
           'BEGIN DBMS_AQADM.GRANT_QUEUE_PRIVILEGE(privilege => ''' || tp.privilege ||
           ''', queue_name => ''' || tp.owner || '.' || tp.table_name ||
           ''', grantee => ''' || tp.grantee || ''', grant_option => ' ||
           DECODE(tp.grantable, 'YES', 'TRUE', 'FALSE') || '); END;' || CHR(10) || '/'
         WHEN tp.type = 'DIRECTORY' THEN
           'GRANT ' || tp.privilege || ' ON DIRECTORY "' || tp.table_name ||
           '" TO "' || tp.grantee || '"' ||
           DECODE(tp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
         ELSE
           'GRANT ' || tp.privilege || ' ON "' || tp.owner || '"."' || tp.table_name ||
           '" TO "' || tp.grantee || '"' ||
           DECODE(tp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
       END
FROM   dba_tab_privs tp
WHERE  tp.table_name NOT LIKE 'BIN$%'
AND    tp.type NOT IN ('USER')
AND    tp.owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
AND    tp.grantee IN (SELECT role FROM dba_roles WHERE oracle_maintained = 'N' AND common = 'NO' AND role NOT IN (&exclude_roles))
ORDER  BY tp.grantee, tp.owner, tp.table_name, tp.privilege;

SELECT CHR(10) || '-- ---- Column-level grants on app objects ----' FROM dual;

SELECT 'GRANT ' || cp.privilege || ' ("' || cp.column_name || '") ON "' ||
       cp.owner || '"."' || cp.table_name || '" TO "' || cp.grantee || '"' ||
       DECODE(cp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
FROM   dba_col_privs cp
WHERE  cp.table_name NOT LIKE 'BIN$%'
AND    cp.owner IN (SELECT username FROM dba_users WHERE oracle_maintained = 'N' AND common = 'NO' AND username NOT IN (&exclude_users))
AND    cp.grantee IN (SELECT role FROM dba_roles WHERE oracle_maintained = 'N' AND common = 'NO' AND role NOT IN (&exclude_roles))
ORDER  BY cp.grantee, cp.owner, cp.table_name, cp.column_name;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 08_role_object_grants.sql - check 08_role_object_grants.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- Reference: roles_full_ddl.sql - COMPLETE DDL per role, grouped
--     For review / documentation, or to rebuild a single role.
--     Not part of the run order (object grants need the objects to exist).
--     Limit with DEFINE role_filter (LIKE pattern) at the top.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="16" data-file="roles_full_ddl.sql" data-phase="Reference" data-desc="Complete DDL per role in one place. Reference only - not part of the run order.">' FROM dual;
SELECT '-- roles_full_ddl.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || '   role_filter = &role_filter' || CHR(10) ||
       'SPOOL roles_full_ddl.log' || CHR(10) ||
       'PROMPT Running roles_full_ddl.sql - output is written to roles_full_ddl.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

WITH app_roles AS (
       SELECT role FROM dba_roles
       WHERE  oracle_maintained = 'N' AND common = 'NO'
       AND    role NOT IN (&exclude_roles)
       AND    role LIKE '&role_filter')
SELECT line
FROM (
  SELECT r.role grp, 0 seq, ' ' k,
         CHR(10) || '-- =====================================================' || CHR(10) ||
         '-- ROLE "' || r.role || '"   authentication: ' || r.authentication_type || CHR(10) ||
         '-- =====================================================' line
  FROM   dba_roles r
  WHERE  r.role IN (SELECT role FROM app_roles)
  UNION ALL
  SELECT r.role, 1, ' ',
       CASE r.authentication_type
         WHEN 'APPLICATION' THEN
           'CREATE ROLE "' || r.role || '" IDENTIFIED USING "' || a.schema || '"."' || a.package || '";'
         WHEN 'PASSWORD' THEN
           -- same password: hash copied from the source with DBMS_METADATA
           RTRIM(TRIM(REPLACE(REPLACE(DBMS_LOB.SUBSTR(DBMS_METADATA.GET_DDL('ROLE', r.role), 4000, 1),
                CHR(10), ' '), CHR(13), ' ')), ';') || ';' || CHR(10) ||
           '-- password role: hash copied from source, the password stays the same'
         WHEN 'EXTERNAL' THEN
           'CREATE ROLE "' || r.role || '" IDENTIFIED EXTERNALLY;'
         WHEN 'GLOBAL' THEN
           'CREATE ROLE "' || r.role || '" IDENTIFIED GLOBALLY;' || CHR(10) ||
           '-- REVIEW (global role - needs the same directory / IAM integration on the target)'
         ELSE
           'CREATE ROLE "' || r.role || '";'
       END
  FROM   dba_roles r
         LEFT JOIN dba_application_roles a ON a.role = r.role
  WHERE  r.role IN (SELECT role FROM app_roles)
  UNION ALL
  SELECT rp.grantee, 2, rp.granted_role,
       'GRANT "' || rp.granted_role || '" TO "' || rp.grantee || '"' ||
       DECODE(rp.admin_option, 'YES', ' WITH ADMIN OPTION') || ';'
  FROM   dba_role_privs rp
  WHERE  rp.grantee IN (SELECT role FROM app_roles)
  UNION ALL
  SELECT sp.grantee, 3, sp.privilege,
       'GRANT ' || sp.privilege || ' TO "' || sp.grantee || '"' ||
       DECODE(sp.admin_option, 'YES', ' WITH ADMIN OPTION') || ';'
  FROM   dba_sys_privs sp
  WHERE  sp.grantee IN (SELECT role FROM app_roles)
  UNION ALL
  SELECT tp.grantee, 4, tp.owner || '.' || tp.table_name || '.' || tp.privilege,
       CASE
         WHEN tp.type = 'EDITION' THEN
           'GRANT ' || tp.privilege || ' ON EDITION "' || tp.table_name ||
           '" TO "' || tp.grantee || '";'
         WHEN tp.type = 'QUEUE' THEN
           'BEGIN DBMS_AQADM.GRANT_QUEUE_PRIVILEGE(privilege => ''' || tp.privilege ||
           ''', queue_name => ''' || tp.owner || '.' || tp.table_name ||
           ''', grantee => ''' || tp.grantee || ''', grant_option => ' ||
           DECODE(tp.grantable, 'YES', 'TRUE', 'FALSE') || '); END;' || CHR(10) || '/'
         WHEN tp.type = 'DIRECTORY' THEN
           'GRANT ' || tp.privilege || ' ON DIRECTORY "' || tp.table_name ||
           '" TO "' || tp.grantee || '"' ||
           DECODE(tp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
         ELSE
           'GRANT ' || tp.privilege || ' ON "' || tp.owner || '"."' || tp.table_name ||
           '" TO "' || tp.grantee || '"' ||
           DECODE(tp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
       END
  FROM   dba_tab_privs tp
  WHERE  tp.table_name NOT LIKE 'BIN$%'
  AND    tp.grantee IN (SELECT role FROM app_roles)
  AND    tp.type NOT IN ('USER')
  AND    '&role_filter' <> '%'
  UNION ALL
  -- 4b. all roles (role_filter = '%'): only a count, to keep the file small
  SELECT tp.grantee, 4, ' ',
         '-- object privileges: ' || COUNT(*) || ' (statements are in 07_sys_object_grants.sql / 08_role_object_grants.sql;' ||
         ' set DEFINE role_filter to this role to list them here)'
  FROM   dba_tab_privs tp
  WHERE  tp.table_name NOT LIKE 'BIN$%'
  AND    tp.grantee IN (SELECT role FROM app_roles)
  AND    tp.type NOT IN ('USER')
  AND    '&role_filter' = '%'
  GROUP  BY tp.grantee
  UNION ALL
  SELECT cp.grantee, 5, cp.owner || '.' || cp.table_name || '.' || cp.column_name || '.' || cp.privilege,
       'GRANT ' || cp.privilege || ' ("' || cp.column_name || '") ON "' ||
       cp.owner || '"."' || cp.table_name || '" TO "' || cp.grantee || '"' ||
       DECODE(cp.grantable, 'YES', ' WITH GRANT OPTION') || ';'
  FROM   dba_col_privs cp
  WHERE  cp.table_name NOT LIKE 'BIN$%'
  AND    cp.grantee IN (SELECT role FROM app_roles)
  AND    '&role_filter' <> '%'
  UNION ALL
  SELECT cp.grantee, 5, ' ',
         '-- column privileges: ' || COUNT(*) || ' (set DEFINE role_filter to this role to list them here)'
  FROM   dba_col_privs cp
  WHERE  cp.table_name NOT LIKE 'BIN$%'
  AND    cp.grantee IN (SELECT role FROM app_roles)
  AND    '&role_filter' = '%'
  GROUP  BY cp.grantee
  UNION ALL
  SELECT rp.granted_role, 6, rp.grantee,
         'GRANT "' || rp.granted_role || '" TO "' || rp.grantee || '"' ||
         DECODE(rp.admin_option, 'YES', ' WITH ADMIN OPTION') || ';' ||
         DECODE(rp.default_role, 'NO', '   -- not a default role for this grantee')
  FROM   dba_role_privs rp
  WHERE  rp.granted_role IN (SELECT role FROM app_roles)
)
ORDER BY grp, seq, k;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished roles_full_ddl.sql - check roles_full_ddl.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 09  Grants to app users  (AFTER impdp, only if they failed in impdp)
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="12" data-file="09_user_grants.sql" data-phase="After impdp" data-desc="Role grants, direct system privileges and default roles (only if impdp grants failed).">' FROM dual;
SELECT '-- 09_user_grants.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 09_user_grants.log' || CHR(10) ||
       'PROMPT Running 09_user_grants.sql - output is written to 09_user_grants.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' || CHR(10) ||
       CHR(10) || '-- ---- 1. Roles granted to app users ----' FROM dual;

SELECT 'GRANT "' || rp.granted_role || '" TO "' || rp.grantee || '"' ||
       DECODE(rp.admin_option, 'YES', ' WITH ADMIN OPTION') || ';'
FROM   dba_role_privs rp
WHERE  rp.grantee IN (SELECT username FROM dba_users
                      WHERE  oracle_maintained = 'N' AND common = 'NO'
                      AND    username NOT IN (&exclude_users))
ORDER  BY rp.grantee, rp.granted_role;

SELECT CHR(10) || '-- ---- 2. System privileges granted directly to app users ----' FROM dual;

SELECT 'GRANT ' || sp.privilege || ' TO "' || sp.grantee || '"' ||
       DECODE(sp.admin_option, 'YES', ' WITH ADMIN OPTION') || ';'
FROM   dba_sys_privs sp
WHERE  sp.grantee IN (SELECT username FROM dba_users
                      WHERE  oracle_maintained = 'N' AND common = 'NO'
                      AND    username NOT IN (&exclude_users))
ORDER  BY sp.grantee, sp.privilege;

SELECT CHR(10) || '-- ---- 3. Default roles ----' FROM dual;

SELECT 'ALTER USER "' || grantee || '" DEFAULT ROLE ' ||
       LISTAGG('"' || granted_role || '"', ', ')
         WITHIN GROUP (ORDER BY granted_role) || ';'
FROM   dba_role_privs
WHERE  default_role = 'YES'
AND    granted_role NOT IN (&exclude_roles)
AND    grantee IN (SELECT username FROM dba_users
                   WHERE  oracle_maintained = 'N' AND common = 'NO'
                   AND    username NOT IN (&exclude_users))
GROUP  BY grantee
ORDER  BY grantee;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 09_user_grants.sql - check 09_user_grants.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 10  Public synonyms on app objects  (AFTER impdp)
--     Plain CREATE (not OR REPLACE) so clashes with Oracle-supplied
--     public synonyms raise ORA-00955 instead of overwriting them.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="13" data-file="10_public_synonyms.sql" data-phase="After impdp" data-desc="Public synonyms that point at application objects.">' FROM dual;
SELECT '-- 10_public_synonyms.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 10_public_synonyms.log' || CHR(10) ||
       'PROMPT Running 10_public_synonyms.sql - output is written to 10_public_synonyms.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

SELECT 'CREATE PUBLIC SYNONYM "' || s.synonym_name || '" FOR "' ||
       s.table_owner || '"."' || s.table_name || '"' ||
       CASE WHEN s.db_link IS NOT NULL THEN '@"' || s.db_link || '"' END || ';'
FROM   dba_synonyms s
WHERE  s.owner = 'PUBLIC'
AND    s.table_name NOT LIKE 'BIN$%'
AND    s.table_owner IN (SELECT username FROM dba_users
                         WHERE  oracle_maintained = 'N' AND common = 'NO'
                         AND    username NOT IN (&exclude_users))
ORDER  BY s.table_owner, s.synonym_name;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 10_public_synonyms.sql - check 10_public_synonyms.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 11  Application contexts  (AFTER impdp)
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="14" data-file="11_contexts.sql" data-phase="After impdp" data-desc="Application contexts (CREATE CONTEXT).">' FROM dual;
SELECT '-- 11_contexts.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 11_contexts.log' || CHR(10) ||
       'PROMPT Running 11_contexts.sql - output is written to 11_contexts.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' FROM dual;

SELECT 'CREATE OR REPLACE CONTEXT "' || c.namespace || '" USING "' ||
       c.schema || '"."' || c.package || '"' ||
       CASE c.type
            WHEN 'ACCESSED GLOBALLY'      THEN ' ACCESSED GLOBALLY'
            WHEN 'INITIALIZED EXTERNALLY' THEN ' INITIALIZED EXTERNALLY'
            WHEN 'INITIALIZED GLOBALLY'   THEN ' INITIALIZED GLOBALLY'
       END || ';'
FROM   dba_context c
WHERE  c.schema IN (SELECT username FROM dba_users
                    WHERE  oracle_maintained = 'N' AND common = 'NO'
                    AND    username NOT IN (&exclude_users))
ORDER  BY c.namespace;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 11_contexts.sql - check 11_contexts.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

-- =====================================================================
-- 12  Network ACLs  (AFTER impdp)
--     Host ACEs and wallet ACEs granted to app users/roles.
--     Wallet files themselves must be copied to the target host and the
--     wallet_path adjusted if it changes -> wallet ACEs marked REVIEW.
-- =====================================================================
SELECT '<script type="text/plain" class="sec" data-order="15" data-file="12_network_acls.sql" data-phase="After impdp" data-desc="Host and wallet network ACLs for UTL_HTTP / UTL_SMTP / UTL_TCP.">' FROM dual;
SELECT '-- 12_network_acls.sql  generated ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') ||
       ' from ' || SYS_CONTEXT('USERENV', 'DB_NAME') || CHR(10) ||
       'SPOOL 12_network_acls.log' || CHR(10) ||
       'PROMPT Running 12_network_acls.sql - output is written to 12_network_acls.log' || CHR(10) ||
       'SET TERMOUT OFF' || CHR(10) || 'SET ECHO ON' || CHR(10) || 'WHENEVER SQLERROR CONTINUE' || CHR(10) ||
       CHR(10) || '-- ---- Host ACEs ----' FROM dual;

SELECT CHR(10) ||
       'BEGIN' || CHR(10) ||
       '  DBMS_NETWORK_ACL_ADMIN.APPEND_HOST_ACE(' || CHR(10) ||
       '    host       => ''' || a.host || ''',' || CHR(10) ||
       '    lower_port => ' || NVL(TO_CHAR(a.lower_port), 'NULL') || ',' || CHR(10) ||
       '    upper_port => ' || NVL(TO_CHAR(a.upper_port), 'NULL') || ',' || CHR(10) ||
       '    ace        => xs$ace_type(' || CHR(10) ||
       '                    privilege_list => xs$name_list(' ||
       LISTAGG('''' || LOWER(a.privilege) || '''', ', ')
         WITHIN GROUP (ORDER BY a.privilege) || '),' || CHR(10) ||
       '                    principal_name => ''' || a.principal || ''',' || CHR(10) ||
       '                    principal_type => xs_acl.ptype_db));' || CHR(10) ||
       'END;' || CHR(10) || '/'
FROM   dba_host_aces a
WHERE  a.grant_type = 'GRANT'
AND    a.inverted_principal = 'NO'
AND   (a.principal IN (SELECT username FROM dba_users
                       WHERE  oracle_maintained = 'N' AND common = 'NO'
                       AND    username NOT IN (&exclude_users))
    OR a.principal IN (SELECT role FROM dba_roles
                       WHERE  oracle_maintained = 'N' AND common = 'NO'
                       AND    role NOT IN (&exclude_roles)))
GROUP  BY a.host, a.lower_port, a.upper_port, a.principal
ORDER  BY a.principal, a.host;

SELECT CHR(10) || '-- ---- Wallet ACEs (copy wallet files first; check path) ----' FROM dual;

SELECT CHR(10) ||
       '-- REVIEW wallet: ' || w.wallet_path || CHR(10) ||
       'BEGIN' || CHR(10) ||
       '  DBMS_NETWORK_ACL_ADMIN.APPEND_WALLET_ACE(' || CHR(10) ||
       '    wallet_path => ''' || w.wallet_path || ''',' || CHR(10) ||
       '    ace         => xs$ace_type(' || CHR(10) ||
       '                     privilege_list => xs$name_list(' ||
       LISTAGG('''' || LOWER(w.privilege) || '''', ', ')
         WITHIN GROUP (ORDER BY w.privilege) || '),' || CHR(10) ||
       '                     principal_name => ''' || w.principal || ''',' || CHR(10) ||
       '                     principal_type => xs_acl.ptype_db));' || CHR(10) ||
       'END;' || CHR(10) || '/'
FROM   dba_wallet_aces w
WHERE  w.grant_type = 'GRANT'
AND    w.inverted_principal = 'NO'
AND   (w.principal IN (SELECT username FROM dba_users
                       WHERE  oracle_maintained = 'N' AND common = 'NO'
                       AND    username NOT IN (&exclude_users))
    OR w.principal IN (SELECT role FROM dba_roles
                       WHERE  oracle_maintained = 'N' AND common = 'NO'
                       AND    role NOT IN (&exclude_roles)))
GROUP  BY w.wallet_path, w.principal
ORDER  BY w.principal, w.wallet_path;
SELECT CHR(10) || 'SPOOL OFF' || CHR(10) || 'SET TERMOUT ON' || CHR(10) ||
       'PROMPT Finished 12_network_acls.sql - check 12_network_acls.log for ORA- errors' FROM dual;
SELECT '</script>' FROM dual;

SET DEFINE OFF
SELECT q'~<script>~' || CHR(10) ||
       q'~(function () {~' || CHR(10) ||
       q'~  var colors = {"Overview": "#475467", "Report": "#475467", "impdp": "#7a5af8", "Before impdp": "#2f5bd3", "After impdp": "#079455", "Reference": "#98a2b3"};~' || CHR(10) ||
       q'~  var secs = Array.prototype.slice.call(document.querySelectorAll("script.sec"));~' || CHR(10) ||
       q'~  secs.sort(function (a, b) { return Number(a.dataset.order) - Number(b.dataset.order); });~' || CHR(10) ||
       q'~  var tabs = document.getElementById("tabs"), panels = document.getElementById("panels");~' || CHR(10) ||
       q'~  var list = [];~' || CHR(10) ||
       q'~  var errRe = /ORA-[0-9]{5}|SP2-[0-9]{4}/;~' || CHR(10) ||
       q'~  function el(tag, cls, txt) { var e = document.createElement(tag); if (cls) { e.className = cls; } if (txt != null) { e.textContent = txt; } return e; }~' || CHR(10) ||
       q'~  function tag(phase) { var t = el("span", "tag", phase); t.style.background = colors[phase] || "#475467"; return t; }~' || CHR(10) ||
       q'~  var BIG = 3000;~' || CHR(10) ||
       q'~  function render(b) {~' || CHR(10) ||
       q'~    if (b.rendered) { return; }~' || CHR(10) ||
       q'~    b.rendered = true;~' || CHR(10) ||
       q'~    if (b.lineCount > BIG) {~' || CHR(10) ||
       q'~      b.panel.appendChild(el("div", "big", "Large file: " + b.lineCount + " lines. Line highlighting is switched off to keep the page responsive. " +~' || CHR(10) ||
       q'~        "Use Download and run the file with @" + b.file + " in SQL*Plus, rather than copy and paste."));~' || CHR(10) ||
       q'~      if (b.reviewLines.length) {~' || CHR(10) ||
       q'~        var box = el("div", "rvlist");~' || CHR(10) ||
       q'~        b.reviewLines.slice(0, 500).forEach(function (l) { box.appendChild(el("div", null, l)); });~' || CHR(10) ||
       q'~        b.panel.appendChild(box);~' || CHR(10) ||
       q'~      }~' || CHR(10) ||
       q'~      b.panel.appendChild(el("pre", "plain", b.text));~' || CHR(10) ||
       q'~    } else {~' || CHR(10) ||
       q'~      var pre = el("pre");~' || CHR(10) ||
       q'~      b.all.forEach(function (l) { pre.appendChild(el("span", lineClass(l), l === "" ? " " : l)); });~' || CHR(10) ||
       q'~      b.panel.appendChild(pre);~' || CHR(10) ||
       q'~    }~' || CHR(10) ||
       q'~  }~' || CHR(10) ||
       q'~  function show(i) {~' || CHR(10) ||
       q'~    if (list[i].item) { render(list[i].item); }~' || CHR(10) ||
       q'~    list.forEach(function (x, j) { x.btn.classList.toggle("on", i === j); x.panel.classList.toggle("on", i === j); });~' || CHR(10) ||
       q'~    try { history.replaceState(null, "", "#" + list[i].id); } catch (e) {}~' || CHR(10) ||
       q'~    window.scrollTo(0, 0);~' || CHR(10) ||
       q'~  }~' || CHR(10) ||
       q'~  function lineClass(l) {~' || CHR(10) ||
       q'~    if (/^\s*(--|#)\s*REVIEW/.test(l)) { return "rv"; }~' || CHR(10) ||
       q'~    if (errRe.test(l)) { return "er"; }~' || CHR(10) ||
       q'~    if (/^(-{4} |={5}|[0-9]\.[0-9] )/.test(l)) { return "hd"; }~' || CHR(10) ||
       q'~    if (/^\s*--/.test(l)) { return "cm"; }~' || CHR(10) ||
       q'~    return "";~' || CHR(10) ||
       q'~  }~' || CHR(10) ||
       q'~  function copy(text, b) {~' || CHR(10) ||
       q'~    var old = b.textContent;~' || CHR(10) ||
       q'~    function done() { b.textContent = "Copied"; setTimeout(function () { b.textContent = old; }, 1200); }~' || CHR(10) ||
       q'~    function fallback() { var t = document.createElement("textarea"); t.value = text; document.body.appendChild(t); t.select(); document.execCommand("copy"); t.remove(); done(); }~' || CHR(10) ||
       q'~    if (navigator.clipboard) { navigator.clipboard.writeText(text).then(done, fallback); } else { fallback(); }~' || CHR(10) ||
       q'~  }~' || CHR(10) ||
       q'~  function download(name, text) {~' || CHR(10) ||
       q'~    var a = document.createElement("a");~' || CHR(10) ||
       q'~    a.href = URL.createObjectURL(new Blob([text], {type: "text/plain"}));~'
FROM   dual;
SELECT q'~    a.download = name; document.body.appendChild(a); a.click(); a.remove();~' || CHR(10) ||
       q'~  }~' || CHR(10) ||
       q'~  function addTab(id, label, phase, count, panel, item) {~' || CHR(10) ||
       q'~    var b = el("button");~' || CHR(10) ||
       q'~    var d = el("span", "dot"); d.style.background = colors[phase] || "#475467"; b.appendChild(d);~' || CHR(10) ||
       q'~    b.appendChild(document.createTextNode(label));~' || CHR(10) ||
       q'~    if (count) { b.appendChild(el("span", "badge", String(count))); }~' || CHR(10) ||
       q'~    var idx = list.length;~' || CHR(10) ||
       q'~    b.onclick = function () { show(idx); };~' || CHR(10) ||
       q'~    tabs.appendChild(b); panels.appendChild(panel);~' || CHR(10) ||
       q'~    list.push({id: id, btn: b, panel: panel, item: item});~' || CHR(10) ||
       q'~  }~' || CHR(10) ||
       q'~  var built = secs.map(function (s) {~' || CHR(10) ||
       q'~    var file = s.dataset.file, phase = s.dataset.phase, desc = s.dataset.desc;~' || CHR(10) ||
       q'~    var text = s.textContent.replace(/^\s*\n/, "").replace(/\s+$/, "") + "\n";~' || CHR(10) ||
       q'~    var lines = text.replace(/\n$/, "").split("\n");~' || CHR(10) ||
       q'~    var nonEmpty = lines.filter(function (l) { return l.trim() !== ""; }).length;~' || CHR(10) ||
       q'~    var reviewLines = lines.filter(function (l) { return /^\s*(--|#)\s*REVIEW/.test(l); });~' || CHR(10) ||
       q'~    var review = reviewLines.length;~' || CHR(10) ||
       q'~    var errors = lines.filter(function (l) { return errRe.test(l); }).length;~' || CHR(10) ||
       q'~    var p = el("section", "panel");~' || CHR(10) ||
       q'~    var h = el("div", "ph");~' || CHR(10) ||
       q'~    h.appendChild(el("h2", null, file)); h.appendChild(tag(phase));~' || CHR(10) ||
       q'~    h.appendChild(el("span", "stat", nonEmpty + " lines" + (review ? " | " + review + " REVIEW" : "") + (errors ? " | " + errors + " errors" : "")));~' || CHR(10) ||
       q'~    h.appendChild(el("span", "sp"));~' || CHR(10) ||
       q'~    var c = el("button", "btn", "Copy"); c.onclick = function () { copy(text, c); }; h.appendChild(c);~' || CHR(10) ||
       q'~    var dl = el("button", "btn", "Download " + file); dl.onclick = function () { download(file, text); }; h.appendChild(dl);~' || CHR(10) ||
       q'~    h.appendChild(el("div", "desc", desc));~' || CHR(10) ||
       q'~    p.appendChild(h);~' || CHR(10) ||
       q'~    return {id: file.replace(/[^A-Za-z0-9_]/g, "_"), label: file.replace(/\.(sql|txt)$/, ""), file: file, phase: phase, desc: desc,~' || CHR(10) ||
       q'~            lines: nonEmpty, review: review, errors: errors, panel: p, text: text,~' || CHR(10) ||
       q'~            lineCount: lines.length, reviewLines: reviewLines, all: lines, rendered: false};~' || CHR(10) ||
       q'~  });~' || CHR(10) ||
       q'~  var ov = el("section", "panel");~' || CHR(10) ||
       q'~  var oh = el("div", "ph");~' || CHR(10) ||
       q'~  oh.appendChild(el("h2", null, "Overview")); oh.appendChild(el("span", "sp"));~' || CHR(10) ||
       q'~  var all = el("button", "btn", "Download all files"); oh.appendChild(all);~' || CHR(10) ||
       q'~  oh.appendChild(el("div", "desc", "Run the files on the target PDB as SYS in this order (the .sh file on the DB host as oracle). Click a row to open it. Yellow lines (REVIEW) need a manual decision before running."));~' || CHR(10) ||
       q'~  ov.appendChild(oh);~' || CHR(10) ||
       q'~  var tbl = el("table"), thead = el("tr");~' || CHR(10) ||
       q'~  ["#", "File", "When", "Lines", "REVIEW", "Purpose"].forEach(function (t) { thead.appendChild(el("th", null, t)); });~' || CHR(10) ||
       q'~  tbl.appendChild(thead);~' || CHR(10) ||
       q'~  built.forEach(function (b, i) {~' || CHR(10) ||
       q'~    var tr = el("tr", "go");~' || CHR(10) ||
       q'~    tr.appendChild(el("td", null, String(i + 1)));~' || CHR(10) ||
       q'~    tr.appendChild(el("td", "f", b.file));~'
FROM   dual;
SELECT q'~    var td = el("td"); td.appendChild(tag(b.phase)); tr.appendChild(td);~' || CHR(10) ||
       q'~    tr.appendChild(el("td", null, String(b.lines)));~' || CHR(10) ||
       q'~    var rv = el("td"); if (b.review) { rv.appendChild(el("span", "badge", String(b.review))); } else { rv.textContent = "-"; } tr.appendChild(rv);~' || CHR(10) ||
       q'~    tr.appendChild(el("td", null, b.desc));~' || CHR(10) ||
       q'~    tr.onclick = function () { show(i + 1); };~' || CHR(10) ||
       q'~    tbl.appendChild(tr);~' || CHR(10) ||
       q'~  });~' || CHR(10) ||
       q'~  ov.appendChild(tbl);~' || CHR(10) ||
       q'~  ov.appendChild(el("div", "note", "Order: report and parfile line, then 01-05 before impdp, then impdp, then the mkdir script and 06-12 after impdp, then recompile with utlrp.sql. roles_full_ddl.sql is reference only."));~' || CHR(10) ||
       q'~  all.onclick = function () {~' || CHR(10) ||
       q'~    built.forEach(function (b, i) { setTimeout(function () { download(b.file, b.text); }, i * 300); });~' || CHR(10) ||
       q'~  };~' || CHR(10) ||
       q'~  addTab("overview", "Overview", "Overview", 0, ov);~' || CHR(10) ||
       q'~  built.forEach(function (b) { addTab(b.id, b.label, b.phase, b.review, b.panel, b); });~' || CHR(10) ||
       q'~  var want = (location.hash || "").slice(1), start = 0;~' || CHR(10) ||
       q'~  list.forEach(function (x, i) { if (x.id === want) { start = i; } });~' || CHR(10) ||
       q'~  show(start);~' || CHR(10) ||
       q'~})();~' || CHR(10) ||
       q'~</script>~' || CHR(10) ||
       q'~</body>~' || CHR(10) ||
       q'~</html>~'
FROM   dual;
SET DEFINE ON
SPOOL OFF

SET TERMOUT ON
PROMPT
PROMPT Report written to: &out_file
PROMPT Open it in a browser: one tab per output (Overview, DB info, impdp params, 01-12,
PROMPT roles_full_ddl). Use "Download" on a tab to get that .sql / .sh file.
PROMPT Check yellow "REVIEW" lines before running.
PROMPT
