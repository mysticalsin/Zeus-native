// node:sqlite with D1's API (prepare().bind().first()/all()/run(), batch() in one transaction),
// so the portal core runs the same SQL locally and on Cloudflare D1.
import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { SCHEMA } from '../core/schema.js';

const MAX_STMT_CACHE = 128;

class Statement {
  constructor(owner, sql, args = []) { this.owner = owner; this.sql = sql; this.args = args; }
  bind(...args) { return new Statement(this.owner, this.sql, args.map((a) => (a === undefined ? null : a))); }
  stmt() { return this.owner.cachedStatement(this.sql); }
  async first() { const row = this.stmt().get(...this.args); return row ? { ...row } : null; }
  async all() { return { results: this.stmt().all(...this.args).map((r) => ({ ...r })), success: true }; }
  async run() { const r = this.stmt().run(...this.args); return { success: true, meta: { changes: Number(r.changes), last_row_id: Number(r.lastInsertRowid) } }; }
  runSync() { const r = this.stmt().run(...this.args); return { success: true, meta: { changes: Number(r.changes) } }; }
}

export class LocalD1 {
  constructor(file) {
    if (file !== ':memory:') fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
    this.db = new DatabaseSync(file);
    this.stmtCache = new Map();
    this.db.exec('PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA busy_timeout = 3000; PRAGMA foreign_keys = ON; PRAGMA temp_store = MEMORY; PRAGMA cache_size = -16000;');
    this.db.exec(SCHEMA);
    if (file !== ':memory:') { for (const f of [file, `${file}-wal`, `${file}-shm`]) { try { fs.chmodSync(f, 0o600); } catch { /* not yet */ } } }
  }
  cachedStatement(sql) {
    const hit = this.stmtCache.get(sql);
    if (hit) return hit;
    const compiled = this.db.prepare(sql);
    if (this.stmtCache.size >= MAX_STMT_CACHE) {
      const oldest = this.stmtCache.keys().next().value;
      this.stmtCache.delete(oldest);
    }
    this.stmtCache.set(sql, compiled);
    return compiled;
  }
  prepare(sql) { return new Statement(this, sql); }
  async batch(statements) {
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const out = statements.map((s) => s.runSync());
      this.db.exec('COMMIT');
      return out;
    } catch (error) { this.db.exec('ROLLBACK'); throw error; }
  }
  close() { this.stmtCache.clear(); this.db.close(); }
}
