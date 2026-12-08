
'use strict';
const express = require('express');
const path = require('path');
const crypto = require('crypto');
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
  pool.on('error', err => console.error('[db] idle client error:', err.message));
}

function requireDb(_req, res, next) {
  if (!pool) return res.status(503).json({ error: 'database_unavailable' });
  next();
}

function cookieSecret() {
  return process.env.SESSION_SECRET || DATABASE_URL || '';
}

function signGuestId(id) {
  return crypto.createHmac('sha256', cookieSecret()).update(String(id)).digest('hex');
}

function readCookie(req, name) {
  const raw = req.headers.cookie || '';
  const part = raw.split(';').map(x => x.trim()).find(x => x.startsWith(name + '='));
  return part ? decodeURIComponent(part.slice(name.length + 1)) : '';
}

async function guestMember(req, res) {
  const token = readCookie(req, 'tradax_guest');

  if (token) {
    const pieces = token.split('.');
    if (pieces.length === 2 && /^\d+$/.test(pieces[0])) {
      const expected = signGuestId(pieces[0]);
      const a = Buffer.from(pieces[1]);
      const b = Buffer.from(expected);

      if (a.length === b.length && crypto.timingSafeEqual(a, b)) {
        const found = await pool.query(
          'SELECT id FROM members WHERE id=$1 AND status <> $2',
          [pieces[0], 'closed']
        );
        if (found.rowCount) return pieces[0];
      }
    }
  }

  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const m = await client.query(
      "INSERT INTO members(display_name,status) VALUES ('TRADAX Guest','pending') RETURNING id"
    );
    const id = m.rows[0].id;

    await client.query(
      "INSERT INTO wallets(member_id,currency,available,locked) VALUES ($1,'PHP',0,0) ON CONFLICT (member_id) DO NOTHING",
      [id]
    );

    await client.query('COMMIT');

    const value = String(id) + '.' + signGuestId(id);
    res.cookie('tradax_guest', value, {
      httpOnly: true,
      secure: process.env.NODE_ENV === 'production',
      sameSite: 'lax',
      path: '/',
      maxAge: 30 * 24 * 60 * 60 * 1000
    });

    return String(id);
  } catch (e) {
    await client.query('ROLLBACK').catch(() => {});
    throw e;
  } finally {
    client.release();
  }
}

app.get('/api/health', async (_req, res) => {
  const base = {
    ok: true,
    service: 'tradax-api',
    databaseConfigured: Boolean(DATABASE_URL),
    database: 'not-tested'
  };

  if (!pool) {
    return res.status(503).json({
      ...base,
      ok: false,
      database: 'missing DATABASE_URL'
    });
  }

  try {
    await pool.query('SELECT 1');
    return res.json({ ...base, database: 'connected' });
  } catch (e) {
    console.error('[db] health check failed:', e.message);
    return res.status(503).json({
      ...base,
      ok: false,
      database: 'connection-failed'
    });
  }
});

// Guest wallet endpoints are read-only.
// No public credit/debit endpoint exists.
app.get('/api/wallet', requireDb, async (req, res) => {
  try {
    const memberId = await guestMember(req, res);
    const q = await pool.query(
      `SELECT
        w.available::text AS available,
        w.locked::text AS locked,
        w.currency,
        (SELECT COUNT(*)::int
         FROM wallet_ledger l
         WHERE l.member_id=w.member_id AND l.status='posted') AS "ledgerCount"
       FROM wallets w WHERE w.member_id=$1`,
      [memberId]
    );

    if (!q.rowCount) {
      return res.status(404).json({ error: 'wallet_not_found' });
    }

    const w = q.rows[0];
    return res.json({
      currency: w.currency,
      available: Number(w.available),
      locked: Number(w.locked),
      ledgerCount: w.ledgerCount,
      mode: 'guest_read_only'
    });
  } catch (e) {
    console.error('[wallet] read failed:', e.message);
    return res.status(500).json({ error: 'wallet_read_failed' });
  }
});

app.get('/api/wallet/ledger', requireDb, async (req, res) => {
  try {
    const memberId = await guestMember(req, res);
    const raw = Number(req.query.limit || 10);
    const limit = Number.isInteger(raw) ? Math.min(50, Math.max(1, raw)) : 10;

    const q = await pool.query(
      `SELECT
        reference,
        entry_type AS "entryType",
        amount::text AS amount,
        direction,
        created_at AS "createdAt"
       FROM wallet_ledger
       WHERE member_id=$1 AND status='posted'
       ORDER BY created_at DESC, id DESC
       LIMIT $2`,
      [memberId, limit]
    );

    return res.json({
      entries: q.rows.map(x => ({ ...x, amount: Number(x.amount) }))
    });
  } catch (e) {
    console.error('[wallet] ledger read failed:', e.message);
    return res.status(500).json({ error: 'ledger_read_failed' });
  }
});

app.get('/api', (_req, res) => {
  res.json({
    name: 'TRADAX API',
    version: '1.1.0',
    health: '/api/health',
    wallet: '/api/wallet'
  });
});

app.use(express.static(path.join(__dirname), { extensions: ['html'] }));
app.get('*', (_req, res) => res.sendFile(path.join(__dirname, 'index.html')));

const server = app.listen(PORT, '0.0.0.0', () => {
  console.log(`[server] TRADAX listening on ${PORT}`);
  console.log(`[db] DATABASE_URL configured: ${Boolean(DATABASE_URL)}`);
});

async function shutdown(signal) {
  console.log(`[server] ${signal} received`);
  server.close(async () => {
    if (pool) await pool.end().catch(() => {});
    process.exit(0);
  });
  setTimeout(() => process.exit(1), 10000).unref();
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
