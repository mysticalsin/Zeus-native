import assert from 'node:assert/strict';
import http from 'node:http';
import { test } from 'node:test';
import { LocalD1 } from '../local/d1.js';
import { startServer } from '../local/server.js';
import { device, setup } from './helpers.js';

function explain(db, sql) {
  return db.db.prepare(`EXPLAIN QUERY PLAN ${sql}`).all().map((r) => r.detail);
}

function spyPrepare(db) {
  const queries = [];
  const origPrepare = db.prepare.bind(db);
  db.prepare = (sql) => {
    queries.push(sql.replace(/\s+/g, ' ').trim());
    return origPrepare(sql);
  };
  return {
    queries,
    reset() { queries.length = 0; },
    restore() { db.prepare = origPrepare; },
  };
}

test('SQLite query plans use indexes and covering indexes without temp B-tree sorts', () => {
  const db = new LocalD1(':memory:');
  try {
    const listEmpty = explain(db, `WITH page AS MATERIALIZED (SELECT l.* FROM licenses l ORDER BY l.issued DESC, l.rowid DESC LIMIT ?)
      SELECT p.*, (SELECT count(*) FROM activations a WHERE a.license_id = p.id) AS used FROM page p`);
    assert.ok(listEmpty.some((d) => d.includes('USING INDEX licenses_issued')), `expected licenses_issued, got: ${listEmpty}`);
    assert.ok(!listEmpty.some((d) => d.includes('TEMP B-TREE')), `unexpected temp sort: ${listEmpty}`);

    const listRevoked = explain(db, `WITH page AS MATERIALIZED (SELECT l.* FROM licenses l WHERE l.status = 'revoked' ORDER BY l.issued DESC, l.rowid DESC LIMIT ?)
      SELECT p.*, (SELECT count(*) FROM activations a WHERE a.license_id = p.id) AS used FROM page p`);
    assert.ok(listRevoked.some((d) => d.includes('USING INDEX licenses_status_issued')), `expected licenses_status_issued, got: ${listRevoked}`);
    assert.ok(!listRevoked.some((d) => d.includes('TEMP B-TREE')), `unexpected temp sort: ${listRevoked}`);

    const statsPlan = explain(db, `SELECT count(*) AS total,
      coalesce(sum(CASE WHEN status != 'revoked' AND (expires IS NULL OR expires >= ?) THEN 1 ELSE 0 END), 0) AS active,
      coalesce(sum(CASE WHEN status = 'revoked' THEN 1 ELSE 0 END), 0) AS revoked,
      coalesce(sum(CASE WHEN status != 'revoked' AND expires IS NOT NULL AND expires < ? THEN 1 ELSE 0 END), 0) AS expired,
      coalesce(sum(CASE WHEN plan = 'lifetime' AND status != 'revoked' AND (expires IS NULL OR expires >= ?) THEN 1 ELSE 0 END), 0) AS lifetime,
      (SELECT count(*) FROM activations) AS activations
      FROM licenses`);
    assert.ok(statsPlan.some((d) => d.includes('COVERING INDEX licenses_status_expires_plan')), `expected covering stats index, got: ${statsPlan}`);

    const revocationsPlan = explain(db, `SELECT id FROM licenses WHERE status = 'revoked' ORDER BY id`);
    assert.ok(revocationsPlan.some((d) => d.includes('COVERING INDEX licenses_revoked_id')), `expected partial covering index, got: ${revocationsPlan}`);
    assert.ok(!revocationsPlan.some((d) => d.includes('TEMP B-TREE')), `unexpected temp sort: ${revocationsPlan}`);

    const activationsPlan = explain(db, `SELECT device, name, created, last_seen FROM activations WHERE license_id = ? ORDER BY created`);
    assert.ok(activationsPlan.some((d) => d.includes('COVERING INDEX activations_license_created')), `expected covering activations index, got: ${activationsPlan}`);
    assert.ok(!activationsPlan.some((d) => d.includes('TEMP B-TREE')), `unexpected temp sort: ${activationsPlan}`);

    const auditPlan = explain(db, `SELECT * FROM audit WHERE license_id = ? ORDER BY id DESC LIMIT ?`);
    assert.ok(auditPlan.some((d) => d.includes('USING INDEX audit_license_id')), `expected audit_license_id, got: ${auditPlan}`);
    assert.ok(!auditPlan.some((d) => d.includes('TEMP B-TREE')), `unexpected temp sort: ${auditPlan}`);
  } finally {
    db.close();
  }
});

test('portal routes eliminate redundant SELECTs and N+1 lookups', async () => {
  const { db, portal, router } = await setup();
  const spy = spyPrepare(db);
  try {
    // Sign in via setup.
    const setupRes = await router.handle(new Request('http://127.0.0.1:8790/api/setup', {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-zeus-portal': '1' },
      body: JSON.stringify({ passphrase: 'correct horse battery' }),
    }));
    const cookie = setupRes.headers.get('set-cookie').split(';')[0];
    const adminHeaders = { 'content-type': 'application/json', 'x-zeus-portal': '1', cookie };

    // POST /api/licenses: INSERT + audit log in batch; zero post-insert SELECTs.
    spy.reset();
    const made = await (await router.handle(new Request('http://127.0.0.1:8790/api/licenses', {
      method: 'POST',
      headers: adminHeaders,
      body: JSON.stringify({ email: 'fast@zeus.io', plan: 'lifetime', seats: 2 }),
    }))).json();
    assert.equal(made.ok, true);
    assert.equal(spy.queries.filter((s) => s.startsWith('SELECT')).length, 0, `unexpected SELECTs on issue: ${spy.queries}`);

    // GET /api/licenses/:id: exactly 3 SELECTs (license, activations, audit); email reuses fetched license.
    spy.reset();
    const detail = await (await router.handle(new Request(`http://127.0.0.1:8790/api/licenses/${made.license.id}`, {
      headers: { cookie },
    }))).json();
    assert.equal(detail.ok, true);
    assert.equal(detail.email.to, 'fast@zeus.io');
    assert.equal(spy.queries.length, 3, `expected 3 queries on detail, got ${spy.queries.length}: ${spy.queries}`);

    // GET /api/stats: exactly 1 aggregate query.
    spy.reset();
    const statsRes = await (await router.handle(new Request('http://127.0.0.1:8790/api/stats', {
      headers: { cookie },
    }))).json();
    assert.equal(statsRes.stats.total, 1);
    assert.equal(statsRes.stats.active, 1);
    assert.equal(statsRes.stats.lifetime, 1);
    assert.equal(spy.queries.length, 1, `expected 1 query on stats, got ${spy.queries.length}: ${spy.queries}`);

    // POST /api/v1/deactivate: no activations SELECT.
    await portal.activate({ key: made.license.key, device, name: 'Studio' });
    spy.reset();
    const deact = await portal.deactivate({ key: made.license.key, device });
    assert.equal(deact.freed, true);
    assert.ok(!spy.queries.some((s) => s.startsWith('SELECT') && s.includes('FROM activations')), `unexpected activations SELECT on deactivate: ${spy.queries}`);

    // LocalD1 statement cache reuses prepared statements.
    assert.ok(db.stmtCache.size > 0 && db.stmtCache.size <= 128);
  } finally {
    spy.restore();
    db.close();
  }
});

test('list() filters state in SQL before LIMIT and escapes LIKE metacharacters', async () => {
  const { clock, db, portal } = await setup({ now: 1_800_000_000 });
  try {
    const rev1 = await portal.issue({ email: 'rev1@zeus.io', name: '100%_real' });
    clock.t += 10;
    const rev2 = await portal.issue({ email: 'rev2@zeus.io', name: '100XXreal' });
    await portal.revoke(rev1.id, { reason: 'refund' });
    await portal.revoke(rev2.id, { reason: 'refund' });
    clock.t += 10;
    const trial = await portal.issue({ plan: 'trial', email: 'expired@zeus.io' });
    // Add 5 newer active licenses so revoked ones would fall past LIMIT 2 if filtered in JS.
    for (let i = 0; i < 5; i++) {
      clock.t += 10;
      await portal.issue({ email: `active${i}@zeus.io`, plan: i === 0 ? 'annual' : 'lifetime' });
    }
    clock.t += 20 * 86_400; // expire the 14-day trial

    const revokedPage = await portal.list({ state: 'revoked', limit: 2 });
    assert.deepEqual(revokedPage.map((r) => r.id), [rev2.id, rev1.id]);

    const expiredPage = await portal.list({ state: 'expired', limit: 2 });
    assert.deepEqual(expiredPage.map((r) => r.id), [trial.id]);

    assert.deepEqual(await portal.list({ state: 'nonexistent' }), []);

    // Literal '%' and '_' search must match only '100%_real', not '100XXreal'.
    const literalMatch = await portal.list({ q: '100%_' });
    assert.deepEqual(literalMatch.map((r) => r.id), [rev1.id]);

    // Stats aggregate matches exact counts across all categories.
    const active = (await portal.list({ state: 'active' }))[0];
    await portal.activate({ key: active.key, device, name: 'Book' });
    const stats = await portal.stats();
    assert.deepEqual(stats, { total: 8, active: 5, revoked: 2, expired: 1, activations: 1, lifetime: 4 });
  } finally {
    db.close();
  }
});

test('local server enforces 256 KiB MAX_BODY and configures HTTP timeouts', async () => {
  const { db, portal, secrets, config } = await setup();
  const server = await startServer({ portal, secrets, config, port: 0 });
  try {
    const { port } = server.address();
    assert.equal(server.requestTimeout, 30_000);
    assert.equal(server.headersTimeout, 10_000);
    assert.equal(server.keepAliveTimeout, 5_000);

    const status = await new Promise((resolve, reject) => {
      const req = http.request({
        host: '127.0.0.1',
        port,
        path: '/api/v1/activate',
        method: 'POST',
        headers: { host: `127.0.0.1:${port}`, 'content-type': 'application/json' },
      }, (res) => {
        res.resume();
        resolve(res.statusCode);
      });
      req.on('error', (err) => {
        // Server destroys the socket after writing 413; ECONNRESET/EPIPE is expected if client still writes.
        if (['ECONNRESET', 'EPIPE'].includes(err.code)) return;
        reject(err);
      });
      req.end('x'.repeat(260 * 1024));
    });
    assert.equal(status, 413);
  } finally {
    server.close();
    db.close();
  }
});
