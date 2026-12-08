
'use strict';

const fs = require('fs');
const path = require('path');
const { Pool } = require('pg');

if (!process.env.DATABASE_URL) {
  console.error('DATABASE_URL is missing. Set it in Railway Variables first.');
  process.exit(1);
}

const sslDisabled =
  String(process.env.DB_SSL || '').toLowerCase() === 'false';

const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: sslDisabled ? false : { rejectUnauthorized: false },
  connectionTimeoutMillis: 10000
});

(async () => {
  const sql = fs.readFileSync(
    path.join(__dirname, 'schema.sql'),
    'utf8'
  );

  const client = await pool.connect();

  try {
    await client.query('BEGIN');
    await client.query(sql);
    await client.query('COMMIT');

    console.log('TRADAX schema migration completed successfully.');
  } catch (error) {
    await client.query('ROLLBACK');
    console.error('TRADAX schema migration failed:', error.message);
    process.exitCode = 1;
  } finally {
    client.release();
    await pool.end();
  }
})().catch(async error => {
  console.error('Migration could not connect:', error.message);
  await pool.end().catch(() => {});
  process.exit(1);
});
