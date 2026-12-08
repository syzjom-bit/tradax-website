'use strict';

const fs = require('fs');
const path = require('path');
const { Pool } = require('pg');

const databaseUrl = process.env.DATABASE_URL;

if (!databaseUrl) {
  console.error('[migration] DATABASE_URL is missing. Set it in Railway Variables.');
  process.exit(1);
}

const schemaPath = path.join(__dirname, 'schema.sql');

if (!fs.existsSync(schemaPath)) {
  console.error('[migration] schema.sql was not found in the repository root.');
  process.exit(1);
}

const rawSchema = fs.readFileSync(schemaPath, 'utf8').replace(/^\uFEFF/, '');

function extractSchema(source) {
  // If the all-in-one instructions file was accidentally pasted into schema.sql,
  // run only the section explicitly marked FILE: schema.sql.
  const marker = /^\s*FILE:\s*schema\.sql\s*$/im;
  const match = marker.exec(source);

  if (match) {
    const afterMarker = source.slice(match.index + match[0].length);
    const nextFile = /^\s*={5,}\s*\r?\n\s*FILE:\s*[^ \r\n]+\s*$/im.exec(afterMarker);
    return (nextFile ? afterMarker.slice(0, nextFile.index) : afterMarker)
      .replace(/^\s*={5,}\s*$/gm, '')
      .trim();
  }

  // A normal schema.sql should contain SQL only. Do not silently execute
  // a pasted README/code bundle or any other non-SQL content.
  if (/^\s*={5,}\s*$/m.test(source) || /^\s*FILE:\s*\w+/im.test(source)) {
    throw new Error(
      'schema.sql contains bundle separators or multiple file sections. ' +
      'Replace schema.sql with the SQL-only schema file before deploying.'
    );
  }

  return source.trim();
}

let schemaSql;
try {
  schemaSql = extractSchema(rawSchema);
  if (!schemaSql || !/CREATE\s+TABLE|ALTER\s+TABLE/i.test(schemaSql)) {
    throw new Error('No PostgreSQL schema statements were found in schema.sql.');
  }
} catch (error) {
  console.error('[migration] ' + error.message);
  process.exit(1);
}

const sslDisabled = String(process.env.DB_SSL || '').toLowerCase() === 'false';
const pool = new Pool({
  connectionString: databaseUrl,
  ssl: sslDisabled ? false : { rejectUnauthorized: false },
  max: 2,
  connectionTimeoutMillis: 10000,
  statement_timeout: 30000
});

(async () => {
  const client = await pool.connect();

  try {
    await client.query('BEGIN');
    await client.query(schemaSql);
    await client.query('COMMIT');
    console.log('[migration] TRADAX PostgreSQL schema migration completed successfully.');
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    console.error('[migration] TRADAX schema migration failed:', error.message);
    process.exitCode = 1;
  } finally {
    client.release();
    await pool.end();
  }
})().catch(async error => {
  console.error('[migration] Database connection/migration error:', error.message);
  await pool.end().catch(() => {});
  process.exit(1);
});
