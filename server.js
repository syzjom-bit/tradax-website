'use strict';

const express = require('express');
const path = require('path');
const { Pool } = require('pg');

const app = express();
const PORT = Number(process.env.PORT || 3000);
const DATABASE_URL = process.env.DATABASE_URL;

app.disable('x-powered-by');
app.use(express.json({ limit: '1mb' }));

let pool = null;
if (DATABASE_URL) {
  const sslDisabled = String(process.env.DB_SSL || '').toLowerCase() === 'false';
  pool = new Pool({
    connectionString: DATABASE_URL,
    ssl: sslDisabled ? false : { rejectUnauthorized: false },
    max: 5,
    idleTimeoutMillis: 30000,
    connectionTimeoutMillis: 10000,
    statement_timeout: 10000
  });
  pool.on('error', (err) => {
    console.error('[db] idle client error:', err.message);
  });
}

// Public diagnostic only: never returns credentials or the connection string.
app.get('/api/health', async (_req, res) => {
  const result = {
    ok: true,
    service: 'tradax-api',
    databaseConfigured: Boolean(DATABASE_URL),
    database: 'not-tested'
  };

  if (!pool) {
    return res.status(503).json({ ...result, ok: false, database: 'missing DATABASE_URL' });
  }

  try {
    await pool.query('SELECT 1 AS connected');
    return res.json({ ...result, database: 'connected' });
  } catch (err) {
    console.error('[db] health check failed:', err.message);
    return res.status(503).json({
      ...result,
      ok: false,
      database: 'connection-failed',
      message: 'Database connection failed. Check Railway logs; secrets are not displayed here.'
    });
  }
});

app.get('/api', (_req, res) => {
  res.json({ name: 'TRADAX API', version: '1.0.0', health: '/api/health' });
});

// Keep the existing TRADAX V3.5 interface intact while the backend is introduced.
app.use(express.static(path.join(__dirname), { extensions: ['html'] }));
app.get('*', (_req, res) => res.sendFile(path.join(__dirname, 'index.html')));

const server = app.listen(PORT, '0.0.0.0', () => {
  console.log(`[server] TRADAX listening on port ${PORT}`);
  console.log(`[db] DATABASE_URL configured: ${Boolean(DATABASE_URL)}`);
});

async function shutdown(signal) {
  console.log(`[server] ${signal} received; shutting down`);
  server.close(async () => {
    if (pool) await pool.end().catch(() => {});
    process.exit(0);
  });
  setTimeout(() => process.exit(1), 10000).unref();
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
