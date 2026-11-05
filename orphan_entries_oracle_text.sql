Processing object type SCHEMA_EXPORT/TABLE/INDEX/DOMAIN_INDEX/INDEX
ORA-39083: Object type INDEX:"PDMLINK131"."REPORTTEMPLATE$COMPOSITE" failed to create with error:
ORA-20000: Oracle Text error:
DRG-50857: oracle error in driimp.create_index
ORA-20000: Oracle Text error:
DRG-52204: error while registering index
DRG-10507: duplicate index name: REPORTTEMPLATE$COMPOSITE, owner: PDMLINK131


Failing sql is:
BEGIN
ctxsys.driimp.create_index('REPORTTEMPLATE$COMPOSITE','REPORTTEMPLATE',USER,
'IDA2A2','2','SYS_NC00044$','10000',
'0','171','8130','172',
NULL, NULL, NULL, 0,'FfRuCY',NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, FALSE, NULL, NULL);




ctxsys.driimp.set_object('DATASTORE','DIRECT_DATASTORE',0);


ctxsys.driimp.set_object('DATATYPE','XMLTYPE_DATATYPE',0);


ctxsys.driimp.set_object('DATAX','SYNCH_DATAX',0);


ctxsys.driimp.set_object('FILTER','NULL_FILTER',0);


ctxsys.driimp.set_object('SECTION_GROUP','PATH_SECTION_GROUP',24);
ctxsys.driimp.set_value('SDATA','1040');
ctxsys.driimp.set_value('SDATA','1041');
ctxsys.driimp.set_value('SDATA','1042');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1040',
'BASIC_SECTION','SECTION_NAME',
'CTXSYS.XQUERY_SEC_GROUPNUM*');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1040',
'BASIC_SECTION','TAG',
'num*');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1040',
'BASIC_SECTION','TOKEN_TYPE',
'101');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1040',
'BASIC_SECTION','VISIBLE',
'0');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1040',
'BASIC_SECTION','DATATYPE',
'2');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1040',
'BASIC_SECTION','OPTIMIZED_FOR',
'2');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1041',
'BASIC_SECTION','SECTION_NAME',
'CTXSYS.XQUERY_SEC_GROUPDB*');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1041',
'BASIC_SECTION','TAG',
'db*');
ctxsys.driimp.set_sub_value('SECTION_ATTRIBUTE','1041',
'B

The import is failing because Oracle Text is trying to create a CONTEXT/XMLINDEX-related index that already exists in the target database.

Key error:



DRG-10507: duplicate index name: REPORTTEMPLATE$COMPOSITE, owner: PDMLINK131
This means Oracle Text attempted to register the index:



PDMLINK131.REPORTTEMPLATE$COMPOSITE
but Oracle Text metadata already contains an index with that name.

Verify the existing index
Check whether the index already exists:



SELECT owner,
       index_name,
       table_name,
       status
FROM dba_indexes
WHERE owner = 'PDMLINK131'
  AND index_name = 'REPORTTEMPLATE$COMPOSITE';
Also check Oracle Text registry:



SELECT idx_owner,
       idx_name,
       idx_table
FROM ctxsys.ctx_indexes
WHERE idx_owner = 'PDMLINK131'
  AND idx_name = 'REPORTTEMPLATE$COMPOSITE';
Common Scenarios
Scenario 1: Index exists physically
If the index is already present:



DROP INDEX PDMLINK131.REPORTTEMPLATE$COMPOSITE;
Then rerun the failed import:



impdp ... TABLE_EXISTS_ACTION=SKIP
or import only the failed object.

Scenario 2: Stale Oracle Text metadata
Sometimes the index has been dropped but Oracle Text metadata still exists.

Check:



SELECT *
FROM ctxsys.ctx_indexes
WHERE idx_owner='PDMLINK131'
AND idx_name='REPORTTEMPLATE$COMPOSITE';
If it exists in CTX_INDEXES but not in DBA_INDEXES, metadata is orphaned.

Try:



EXEC ctx_ddl.drop_index('REPORTTEMPLATE$COMPOSITE');
or



BEGIN
  ctxsys.ctx_adm.remove_index('PDMLINK131','REPORTTEMPLATE$COMPOSITE');
END;
/
(The exact procedure available depends on Oracle version.)

Scenario 3: Existing table from previous import
If the table already exists and Data Pump is trying to recreate only the Oracle Text index:



SELECT owner, table_name
FROM dba_tables
WHERE owner='PDMLINK131'
  AND table_name='REPORTTEMPLATE';
You may need to:

Drop the Oracle Text index.
Recreate it manually after import.
Or exclude indexes during import and rebuild afterward.
Example:



impdp ... EXCLUDE=INDEX
Then generate DDL:



SELECT dbms_metadata.get_ddl(
       'INDEX',
       'REPORTTEMPLATE$COMPOSITE',
       'PDMLINK131')
FROM dual;
Check for invalid Oracle Text metadata
Run:



SELECT pnd_index_name
FROM ctxsys.dr$index
WHERE pnd_index_name='REPORTTEMPLATE$COMPOSITE';
and:



SELECT *
FROM ctxsys.dr$object;
Sometimes old Oracle Text entries remain after incomplete cleanup.

Recommended approach for a PTC Windchill schema import
Since PDMLINK131 looks like a Windchill schema, the safest approach is:

Confirm whether REPORTTEMPLATE$COMPOSITE already exists.
Drop the existing Oracle Text index and cleanup Oracle Text metadata.
Re-run the import for the failed index only:


impdp schemas=PDMLINK131 \
      include=INDEX \
      table_exists_action=skip
Can you provide the Oracle version (11g/12c/19c/21c) and the output of:



SELECT owner,index_name,status
FROM dba_indexes
WHERE owner='PDMLINK131'
AND index_name='REPORTTEMPLATE$COMPOSITE';
 
SELECT *
FROM ctxsys.ctx_indexes
WHERE idx_owner='PDMLINK131'
AND idx_name='REPORTTEMPLATE$COMPOSITE';
That will determine whether this is a real duplicate index or orphaned Oracle Text metadata.






SQL> SELECT owner,
  2         index_name,
  3         table_name,
  4         status
  5  FROM dba_indexes
  6  WHERE owner = 'PDMLINK131'
  7*   AND index_name = 'REPORTTEMPLATE$COMPOSITE';


no rows selected
SQL> SELECT idx_owner,
  2         idx_name,
  3         idx_table
  4  FROM ctxsys.ctx_indexes
  5  WHERE idx_owner = 'PDMLINK131'
  6*   AND idx_name = 'REPORTTEMPLATE$COMPOSITE';


no rows selected
SQL> SELECT *
  2  FROM ctxsys.ctx_indexes
  3  WHERE idx_owner='PDMLINK131'
  4* AND idx_name='REPORTTEMPLATE$COMPOSITE';


no rows selected
SQL>



Since both DBA_INDEXES and CTXSYS.CTX_INDEXES return no rows, the duplicate is likely not in the normal Oracle Text catalog views.

The error is occurring during:



ctxsys.driimp.create_index(...)
which uses Oracle Text's internal import metadata tables. This usually means there is stale Oracle Text metadata left behind from a previous failed import or dropped schema.

Check Oracle Text internal tables
Run as SYS:



SELECT *
FROM ctxsys.dr$index
WHERE lower(idx_name) = lower('REPORTTEMPLATE$COMPOSITE');
Also check:



SELECT *
FROM ctxsys.dr$object
WHERE upper(obj_name) LIKE 'REPORTTEMPLATE$COMPOSITE%';
and:



SELECT owner#, name
FROM sys.obj$
WHERE name = 'REPORTTEMPLATE$COMPOSITE';
If rows are returned from DR$INDEX but not from CTX_INDEXES, you have orphaned metadata.

Verify whether the base table already has a domain index
Check all indexes on the table:



SELECT owner,
       index_name,
       index_type,
       domidx_opstatus,
       status
FROM dba_indexes
WHERE owner='PDMLINK131'
AND table_name='REPORTTEMPLATE';
and:



SELECT owner,
       index_name,
       ityp_owner,
       ityp_name
FROM dba_indexes
WHERE owner='PDMLINK131'
AND table_name='REPORTTEMPLATE'
AND index_type='DOMAIN';
Sometimes Oracle generates a different physical index name while Oracle Text still expects REPORTTEMPLATE$COMPOSITE.

Check for failed import remnants

Look for the DR$ tables associated with the text index:

SQL
SELECT owner,
table_name
FROM dba_tables
WHERE owner='PDMLINK131'
AND table_name LIKE 'DR$%';

Particularly:

SQL
SELECT owner, table_name
FROM dba_tables
WHERE owner='PDMLINK131'
AND table_name LIKE 'DR$REPORTTEMPLATE%';

If these exist while the index does not, they were left behind from a failed Oracle Text index creation.

If this is a brand new schema import

The fastest workaround is often:

Shell
impdp ... EXCLUDE=INDEX

Complete the import, then rebuild the Oracle Text/XML indexes afterward.

Since the failing object is:

SQL
REPORTTEMPLATE$COMPOSITE

which appears to be an Oracle Text XML indexing structure, the application (likely Windchill) can usually recreate it after import.

Most useful next query

Since neither DBA_INDEXES nor CTX_INDEXES shows the index, I'd next run:

SQL
SELECT *
FROM ctxsys.dr$index
WHERE upper(idx_name)='REPORTTEMPLATE$COMPOSITE';

and provide the output.

That will tell us whether this is:

Orphaned Oracle Text metadata in DR$INDEX (most likely), or
Some other object collision during driimp.create_index().
SQL> SELECT * 2 FROM ctxsys.dr$index 3* WHERE lower(idx_name) = lower('REPORTTEMPLATE$COMPOSITE'); 
 IDX_ID IDX_OWNER# IDX_NAME IDX_TABLE_OWNER# IDX_TABLE# IDX_KEY_NAME IDX_KEY_TYPE IDX_TEXT_NAME IDX_TEXT_TYPE IDX_TEXT_LENGTH IDX_DOCID_COUNT IDX_STATUS IDX_VERSION IDX_NEXTID IDX_OPT_TOKEN IDX_OPT_TYPE IDX_OPT_COUNT IDX_LANGUAGE_COLUMN IDX_FORMAT_COLUMN IDX_CHARSET_COLUMN IDX_TYPE IDX_OPTION IDX_SYNC_TYPE IDX_SYNC_MEMORY IDX_SYNC_PARA_DEGREE IDX_SYNC_INTERVAL IDX_SYNC_JOBNAME IDX_SRC_NAME IDX_SRC_ID IDX_CONFIG_COLUMN IDX_AUTO_OPT_TYPE IDX_AUTO_OPT_INTERVAL IDX_AUTO_OPT_PARA_DEGREE _________ ______________ ___________________________ ___________________ _____________ _______________ _______________ ________________ ________________ __________________ __________________ _____________ ______________ _____________ ________________ _______________ ________________ ______________________ ____________________ _____________________ ___________ _____________ ________________ __________________ _______________________ ____________________ ___________________ _______________ _____________ ____________________ ____________________ ________________________ ___________________________ 1302 -4294967295 REPORTTEMPLATE$COMPOSITE 0 0 IDA2A2 2 SYS_NC00044$ 10000 0 171 IMPORT 8130 172 0 FfRuCY 0 
 SQL> SELECT * 2 FROM ctxsys.dr$object 3* WHERE upper(obj_name) LIKE 'REPORTTEMPLATE$COMPOSITE%'; 
 no rows selected SQL> SQL> SELECT owner#, name 2 FROM sys.obj$ 3* WHERE name = 'REPORTTEMPLATE$COMPOSITE'; 
 no rows selected SQL> 


You've found the root cause.

The index does not exist in DBA_INDEXES or CTX_INDEXES, but it does exist in Oracle Text's internal metadata:

SQL
SELECT *
FROM ctxsys.dr$index
WHERE idx_name='REPORTTEMPLATE$COMPOSITE';
 
IDX_ID = 1302
IDX_NAME = REPORTTEMPLATE$COMPOSITE
IDX_STATUS = IMPORT

The significant clue is:

SQL
IDX_STATUS = IMPORT

This indicates a previous Oracle Text import operation started creating the index but never completed successfully. The orphaned row in CTXSYS.DR$INDEX is causing DRG-10507: duplicate index name when Data Pump tries to register the index again.

Verify no corresponding Oracle Text index exists

As SYS:

SQL
SELECT idx_id, idx_name, idx_status
FROM ctxsys.dr$index
WHERE idx_name='REPORTTEMPLATE$COMPOSITE';

You should see the same orphaned entry.

Cleanup

If this is a new/import target environment and the index truly does not exist elsewhere, remove the stale Oracle Text metadata.

First try the supported API:

SQL
BEGIN
ctx_ddl.drop_index('REPORTTEMPLATE$COMPOSITE');
END;
/

If that returns an error because the index does not formally exist, use Oracle Support's typical cleanup approach and remove the orphaned metadata row as SYS.

Before deleting, take a backup of the row:

SQL
CREATE TABLE sys.drg_index_bkp AS
SELECT *
FROM ctxsys.dr$index
WHERE idx_name='REPORTTEMPLATE$COMPOSITE';

Then:

SQL
DELETE FROM ctxsys.dr$index
WHERE idx_name='REPORTTEMPLATE$COMPOSITE';
 
COMMIT;

Verify:

SQL
SELECT *
FROM ctxsys.dr$index
WHERE idx_name='REPORTTEMPLATE$COMPOSITE';

should return:

SQL
no rows selected
Retry the import

After cleanup:

Shell
impdp ...

or rerun only the failed object if appropriate.

Additional sanity checks

Check for any other orphaned IMPORT entries:

SQL
SELECT idx_name,
idx_status
FROM ctxsys.dr$index
WHERE idx_status = 'IMPORT';

If multiple rows appear, they may generate similar failures later in the import.

Recommendation

Since this appears to be a Windchill (PDMLINK131) schema import, I'd also run:

SQL
SELECT idx_name, idx_status
FROM ctxsys.dr$index
WHERE idx_owner# = -4294967295;

The owner value shown in your output:

SQL
IDX_OWNER# = -4294967295

is another indication that the metadata entry is orphaned or partially imported.

At this point, the orphaned row in CTXSYS.DR$INDEX is the direct cause of the DRG-10507 duplicate index name error. Removing that stale metadata entry should allow the Data Pump import to proceed.

SQL> SELECT idx_id, idx_name, idx_status 2 FROM ctxsys.dr$index 3* WHERE idx_name='REPORTTEMPLATE$COMPOSITE'; 
 IDX_ID IDX_NAME IDX_STATUS _________ ___________________________ _____________ 1302 REPORTTEMPLATE$COMPOSITE IMPORT 


The orphaned Oracle Text metadata is confirmed:

SQL
IDX_ID : 1302
IDX_NAME : REPORTTEMPLATE$COMPOSITE
IDX_STATUS : IMPORT

At the same time:

DBA_INDEXES → no row
CTXSYS.CTX_INDEXES → no row
SYS.OBJ$ → no row

This means the index registration was never completed, but Oracle Text still has an internal record for it. When Data Pump executes:

SQL
ctxsys.driimp.create_index(...)

Oracle Text checks CTXSYS.DR$INDEX, finds REPORTTEMPLATE$COMPOSITE, and raises:

Plain Text
DRG-10507: duplicate index name
Recommended cleanup

As SYS, first back up the row:

SQL
CREATE TABLE sys.drg_index_bkp AS
SELECT *
FROM ctxsys.dr$index
WHERE idx_name = 'REPORTTEMPLATE$COMPOSITE';

Verify the backup:

SQL
SELECT COUNT(*)
FROM sys.drg_index_bkp;

Then remove the orphaned metadata:

SQL
DELETE FROM ctxsys.dr$index
WHERE idx_name = 'REPORTTEMPLATE$COMPOSITE';
 
COMMIT;

Verify cleanup:

SQL
SELECT *
FROM ctxsys.dr$index
WHERE idx_name = 'REPORTTEMPLATE$COMPOSITE';

Expected:

Plain Text
no rows selected
Check for more orphaned imports

Before rerunning the import, I'd strongly recommend:

SQL
SELECT idx_id,
idx_name,
idx_status
FROM ctxsys.dr$index
WHERE idx_status = 'IMPORT';

If additional rows are returned, they may fail later in the import with the same error pattern.

After cleanup

Retry the import or rerun the failed objects:

Shell
impdp ...

If another DRG-10507 duplicate index name appears for a different index, query:

SQL
SELECT idx_id, idx_name, idx_status
FROM ctxsys.dr$index
WHERE idx_name = '<failing_index_name>';

and clean up the orphaned IMPORT entry similarly.

One additional question: what Oracle version is this (11.2, 12.1, 12.2, 19c, 21c)? On some releases there are related rows in CTXSYS.DR$PREFERENCE, DR$OBJECT, or DR$INDEX_VALUE that may also need validation before deleting metadata directly.
