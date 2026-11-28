/**
 * Tests de securite de l'API (audit v0.1.0). Chaque test porte l'identifiant du constat qu'il verifie
 * (voir docs/audit/). Les tests marques "constat" ont ete ecrits AVANT le correctif et echouaient.
 */
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { Writable } from 'node:stream';
import WebSocket from 'ws';
import { api, createAdmin, createUser, FakeDevice, localPath, PASSWORD, startHarness, type Harness } from './helpers.js';
import { deviceAuthString } from '../src/protocol.js';

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));
async function until(pred: () => boolean, ms = 3000): Promise<boolean> {
  const t0 = Date.now();
  while (!pred()) { if (Date.now() - t0 > ms) return false; await wait(20); }
  return true;
}

// ---------------------------------------------------------------- controles generaux
describe('API : entrees hostiles et fuites d\'information', () => {
  let h: Harness; let admin: { token: string; id: string };
  beforeAll(async () => { h = await startHarness(); admin = await createAdmin(h, 'admin'); });
  afterAll(async () => { await h.stop(); });

  it('ne revele ni trace d\'appel, ni chemin interne, ni version de framework dans les erreurs', async () => {
    const attempts = await Promise.all([
      fetch(h.base + '/api/auth/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{pas du json' }),
      fetch(h.base + '/api/auth/login', { method: 'POST', headers: { 'content-type': 'text/plain' }, body: 'x' }),
      fetch(h.base + '/api/auth/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{"identifier":1,"password":[]}' }),
      fetch(h.base + '/api/devices/%00', { headers: { authorization: `Bearer ${admin.token}` } }),
      fetch(h.base + '/api/inexistante'),
    ]);
    for (const r of attempts) {
      expect(r.status).toBeGreaterThanOrEqual(400);
      expect(r.status).toBeLessThan(500);
      const t = await r.text();
      expect(t).not.toMatch(/at .*\.(ts|js):\d+|node_modules|\/home\/|\/src\/|fastify|zod/i);
    }
  });

  it('refuse les corps de requete trop gros (413) et les methodes inattendues', async () => {
    const big = await fetch(h.base + '/api/auth/login', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ identifier: 'a'.repeat(100_000), password: 'x' }) });
    expect(big.status).toBe(413);
    expect((await fetch(h.base + '/api/health', { method: 'DELETE' })).status).toBe(404);
    expect((await fetch(h.base + '/api/health', { method: 'TRACE' }).catch(() => ({ status: 400 }))).status).toBeGreaterThanOrEqual(400);
  });

  it('resiste aux injections SQL : aucune erreur 500, base intacte, aucun contournement', async () => {
    const payloads = ["' OR '1'='1", "admin'--", "x'; DROP TABLE users;--", '" OR ""="', "%' UNION SELECT password_hash FROM users--"];
    for (const p of payloads) {
      const r = await api(h, 'POST', '/api/auth/login', { body: { identifier: p, password: p } });
      expect(r.status).toBe(401);
      expect((await api(h, 'GET', `/api/devices/${encodeURIComponent(p)}`, { token: admin.token })).status).not.toBe(500);
      expect((await api(h, 'GET', `/api/library/search?q=${encodeURIComponent(p)}`, { token: admin.token })).status).not.toBe(500);
      expect((await api(h, 'POST', '/api/users', { token: admin.token, body: { username: p, password: PASSWORD } })).status).toBe(400);
    }
    expect((h.ctx.db.prepare('SELECT COUNT(*) AS n FROM users').get() as { n: number }).n).toBeGreaterThan(0);
  });

  it('ignore l\'affectation de masse : un utilisateur ne peut pas s\'elever ni activer un appareil par champs supplementaires', async () => {
    const u = await createUser(h, admin.token, 'vise');
    const d = new FakeDevice();
    await d.pair(h, u.token, 'Mien');
    // champs hors schema ignores ; l'appareil reste en attente
    await api(h, 'PATCH', `/api/devices/${d.deviceId}`, { token: u.token, body: { name: 'ok', status: 'active', owner_id: admin.id, caps: undefined } });
    const row = h.ctx.db.prepare('SELECT status, owner_id FROM devices WHERE id = ?').get(d.deviceId) as { status: string; owner_id: string };
    expect(row.status).toBe('pending');
    expect(row.owner_id).toBe(u.id);
    // un utilisateur simple ne peut pas se donner le role admin
    expect((await api(h, 'PATCH', `/api/users/${u.id}`, { token: u.token, body: { role: 'admin' } })).status).toBe(403);
    expect(h.ctx.auth.getUser(u.id)?.role).toBe('user');
  });

  it('matrice des permissions : routes d\'administration refusees aux non-admins (403) et aux anonymes (401)', async () => {
    const u = await createUser(h, admin.token, 'matrice');
    const routes: [string, string, unknown?][] = [
      ['GET', '/api/users'], ['POST', '/api/users', { username: 'zzzz', password: PASSWORD }], ['PATCH', `/api/users/${u.id}`, { disabled: true }],
      ['DELETE', `/api/users/${u.id}`], ['POST', `/api/users/${u.id}/reset-token`], ['GET', '/api/audit'], ['GET', '/api/status'],
      ['PUT', `/api/devices/x/grants/${u.id}`, { perms: ['music.control'] }], ['DELETE', `/api/devices/x/grants/${u.id}`],
    ];
    for (const [m, p, b] of routes) {
      expect((await api(h, m, p, { token: u.token, body: b })).status, `${m} ${p} (user)`).toBe(403);
      expect((await api(h, m, p, { body: b })).status, `${m} ${p} (anonyme)`).toBe(401);
    }
  });

  it('n\'autorise aucune origine CORS par defaut', async () => {
    const r = await fetch(h.base + '/api/health', { headers: { origin: 'https://evil.example' } });
    expect(r.headers.get('access-control-allow-origin')).toBeNull();
    const pre = await fetch(h.base + '/api/devices', { method: 'OPTIONS', headers: { origin: 'https://evil.example', 'access-control-request-method': 'GET' } });
    expect(pre.headers.get('access-control-allow-origin')).toBeNull();
  });

  it('un message d\'authentification d\'appareil enregistre ne peut pas etre rejoue sur une autre connexion', async () => {
    const d = new FakeDevice();
    await d.pair(h, admin.token, 'Rejeu');
    await api(h, 'POST', `/api/devices/${d.deviceId}/approve`, { token: admin.token, body: {} });
    let captured: string | null = null;
    const a = new WebSocket(h.wsBase + '/ws/device');
    a.on('message', (raw) => {
      const m = JSON.parse(raw.toString());
      if (m.type === 'hello') { const ts = Date.now(); captured = JSON.stringify({ type: 'auth', deviceId: d.deviceId, ts, sig: d.sign(deviceAuthString(d.deviceId, m.nonce, ts)) }); a.send(captured); }
    });
    await new Promise<void>((res) => a.once('open', () => res()));
    expect(await until(() => captured !== null)).toBe(true);
    await wait(200);
    const b = new WebSocket(h.wsBase + '/ws/device');
    b.on('message', () => b.send(captured as string)); // nonce different : la signature ne correspond plus
    await new Promise<void>((res) => b.once('open', () => res()));
    const code = await new Promise<number>((res) => b.once('close', (c) => res(c)));
    expect(code).toBe(4401);
    a.close();
  });

  it('une connexion WebSocket non authentifiee est coupee et les messages geants sont refuses', async () => {
    const ws = new WebSocket(h.wsBase + '/ws/controller');
    await new Promise<void>((res) => ws.once('open', () => res()));
    ws.send('x'.repeat(200_000));
    const code = await new Promise<number>((res) => ws.once('close', (c) => res(c)));
    expect([1009, 1007, 4401]).toContain(code);
  });
});

// ---------------------------------------------------------------- limitation de debit reelle
describe('limitation de debit (valeurs de production)', () => {
  let h: Harness;
  beforeAll(async () => { h = await startHarness({ rateLimitMultiplier: 1 }); await h.ctx.auth.createUser({ username: 'admin', password: PASSWORD, role: 'admin' }); });
  afterAll(async () => { await h.stop(); });

  it('bloque la force brute sur /login (429 apres 10 requetes par minute)', async () => {
    const codes: number[] = [];
    for (let i = 0; i < 14; i++) codes.push((await api(h, 'POST', '/api/auth/login', { body: { identifier: `inconnu${i}`, password: 'x'.repeat(12) } })).status);
    expect(codes.slice(0, 10).every((c) => c === 401)).toBe(true);
    expect(codes.slice(10)).toContain(429);
  });

  it('bloque le devinage de codes d\'association', async () => {
    const d = new FakeDevice();
    const codes: number[] = [];
    for (let i = 0; i < 14; i++) codes.push((await api(h, 'POST', '/api/pairing/register', { body: { code: `ZZZZZZ${i}A`, publicKey: d.publicKeyB64 } })).status);
    expect(codes).toContain(429);
  });
});

// ---------------------------------------------------------------- constats de l'audit
describe('constat NC-001 : adresse IP falsifiable derriere un proxy qui ajoute X-Forwarded-For', () => {
  let h: Harness;
  beforeAll(async () => { h = await startHarness({ trustProxy: true }); });
  afterAll(async () => { await h.stop(); });

  it('utilise l\'adresse ajoutee par le proxy de confiance (la plus a droite), jamais celle fournie par le client', async () => {
    // Un client malveillant envoie une fausse chaine ; le proxy local ajoute l'adresse reelle du client a la fin.
    await api(h, 'POST', '/api/auth/login', { body: { identifier: 'nobody', password: 'x'.repeat(12) }, headers: { 'x-forwarded-for': '6.6.6.6, 9.9.9.9' } });
    // (le compte n'existe pas : l'echec est audite seulement s'il existe ; on utilise un compte reel)
    await createAdmin(h, 'cible');
    await api(h, 'POST', '/api/auth/login', { body: { identifier: 'cible', password: 'faux-faux-faux-faux' }, headers: { 'x-forwarded-for': '6.6.6.6, 9.9.9.9' } });
    const ev = h.ctx.db.prepare("SELECT ip FROM audit WHERE action = 'auth.login_failed' ORDER BY id DESC LIMIT 1").get() as { ip: string };
    expect(ev.ip).toBe('9.9.9.9');
  });
});

describe('constat NC-002 : un Controller dont la session est revoquee continue de recevoir des evenements', () => {
  let h: Harness; let admin: { token: string; id: string };
  beforeAll(async () => { h = await startHarness(); admin = await createAdmin(h, 'admin'); });
  afterAll(async () => { await h.stop(); });

  async function controller(token: string) {
    const ws = new WebSocket(h.wsBase + '/ws/controller'); const msgs: any[] = []; let closed = false;
    ws.on('message', (r) => msgs.push(JSON.parse(r.toString()))); ws.on('close', () => { closed = true; });
    await new Promise<void>((res) => ws.once('open', () => res()));
    ws.send(JSON.stringify({ type: 'auth', token }));
    expect(await until(() => msgs.some((m) => m.type === 'ready'))).toBe(true);
    return { ws, msgs, isClosed: () => closed };
  }

  it('coupe la connexion temps reel a la deconnexion', async () => {
    const u = await createUser(h, admin.token, 'quitte');
    const c = await controller(u.token);
    await api(h, 'POST', '/api/auth/logout', { token: u.token });
    expect(await until(c.isClosed, 2000)).toBe(true);
  });

  it('coupe la connexion quand l\'utilisateur est desactive, et qu\'une session est revoquee depuis une autre', async () => {
    const u = await createUser(h, admin.token, 'banni');
    const c = await controller(u.token);
    await api(h, 'PATCH', `/api/users/${u.id}`, { token: admin.token, body: { disabled: true } });
    expect(await until(c.isClosed, 2000)).toBe(true);

    const v = await createUser(h, admin.token, 'deuxsessions');
    const login2 = await api(h, 'POST', '/api/auth/login', { body: { identifier: 'deuxsessions', password: PASSWORD } });
    const c2 = await controller(login2.body.accessToken);
    const sessions = (await api(h, 'GET', '/api/auth/sessions', { token: v.token })).body;
    const target = (sessions.sessions as { id: string }[]).find((s) => s.id !== sessions.current)!;
    await api(h, 'DELETE', `/api/auth/sessions/${target.id}`, { token: v.token });
    expect(await until(c2.isClosed, 2000)).toBe(true);
  });

  it('ne diffuse plus rien a un utilisateur supprime ou a qui l\'acces a ete retire', async () => {
    const u = await createUser(h, admin.token, 'retire');
    const d = new FakeDevice(); await d.pair(h, admin.token, 'Partage');
    await api(h, 'POST', `/api/devices/${d.deviceId}/approve`, { token: admin.token, body: {} });
    await api(h, 'PUT', `/api/devices/${d.deviceId}/grants/${u.id}`, { token: admin.token, body: { perms: ['device.status'] } });
    await d.connect(h); await d.waitFor((m) => m.type === 'ready');
    const c = await controller(u.token);
    d.send({ type: 'state', state: { playback: { status: 'playing' } } });
    expect(await until(() => c.msgs.some((m) => m.type === 'device.state'))).toBe(true);
    await api(h, 'DELETE', `/api/devices/${d.deviceId}/grants/${u.id}`, { token: admin.token });
    const before = c.msgs.length;
    d.send({ type: 'state', state: { playback: { status: 'paused' } } });
    await wait(300);
    expect(c.msgs.slice(before).some((m) => m.type === 'device.state')).toBe(false);
    d.close(); c.ws.close();
  });
});

describe('constat NC-003 : les liens de flux signes ne doivent pas etre ecrits dans les journaux', () => {
  it('masque le jeton dans l\'URL journalisee', async () => {
    let logs = '';
    const stream = new Writable({ write(chunk, _e, cb) { logs += chunk.toString(); cb(); } });
    const h = await startHarness({ logLevel: 'info' }, { logStream: stream });
    try {
      const admin = await createAdmin(h, 'admin');
      const d = new FakeDevice(); await d.pair(h, admin.token, 'Log');
      await api(h, 'POST', `/api/devices/${d.deviceId}/approve`, { token: admin.token, body: {} });
      await d.connect(h); await d.waitFor((m) => m.type === 'ready');
      await api(h, 'POST', `/api/devices/${d.deviceId}/commands`, { token: admin.token, body: { type: 'playback.play', payload: { trackIds: ['s1'], mode: 'stream' } } });
      d.send({ type: 'links.request', reqId: 'r', kind: 'stream', ids: ['s1'] });
      const link = (await d.waitFor((m) => m.type === 'links.response')).links.s1.url as string;
      const token = localPath(link).replace('/s/', '');
      expect((await fetch(h.base + localPath(link))).status).toBe(200);
      await wait(200);
      expect(logs).toContain('/s/');           // la requete est bien journalisee...
      expect(logs).not.toContain(token);       // ...mais sans le jeton
      expect(logs).not.toContain(token.split('.')[1]!); // ni la signature seule
      d.close();
    } finally { await h.stop(); }
  });
});

describe('constat NC-004 : croissance non bornee (file de commandes, tables de sessions)', () => {
  let h: Harness; let admin: { token: string; id: string };
  beforeAll(async () => { h = await startHarness(); admin = await createAdmin(h, 'admin'); });
  afterAll(async () => { await h.stop(); });

  it('limite le nombre de commandes en attente par appareil hors ligne', async () => {
    const d = new FakeDevice(); await d.pair(h, admin.token, 'Hors ligne');
    await api(h, 'POST', `/api/devices/${d.deviceId}/approve`, { token: admin.token, body: {} });
    const codes: number[] = [];
    for (let i = 0; i < 260; i++) codes.push((await api(h, 'POST', `/api/devices/${d.deviceId}/commands`, { token: admin.token, body: { type: 'playback.pause' } })).status);
    expect(codes.filter((c) => c === 202).length).toBeLessThanOrEqual(200);
    expect(codes).toContain(429);
  });

  it('purge les sessions expirees, les codes d\'association perimes et les anciennes commandes', async () => {
    const u = await createUser(h, admin.token, 'ancien');
    const old = Date.now() - 400 * 24 * 3600_000;
    h.ctx.db.prepare('UPDATE sessions SET abs_exp = ?, refresh_exp = ? WHERE user_id = ?').run(old, old, u.id);
    h.ctx.db.prepare("INSERT INTO pairing_codes (code_hash, owner_id, name, caps, expires_at) VALUES ('deadbeef', ?, 'x', '[]', ?)").run(u.id, old);
    const n = h.ctx.housekeeping();
    expect(n.sessions).toBeGreaterThanOrEqual(1);
    expect(h.ctx.db.prepare("SELECT COUNT(*) AS n FROM pairing_codes WHERE code_hash='deadbeef'").get()).toEqual({ n: 0 });
    expect(h.ctx.db.prepare('SELECT COUNT(*) AS n FROM sessions WHERE user_id = ?').get(u.id)).toEqual({ n: 0 });
  });
});

describe('constat NC-005 : delais de requete', () => {
  it('definit un delai de reception des requetes (anti-slowloris)', async () => {
    const h = await startHarness();
    try { expect(h.ctx.app.server.requestTimeout).toBeGreaterThan(0); expect(h.ctx.app.server.requestTimeout).toBeLessThanOrEqual(60_000); }
    finally { await h.stop(); }
  });
});

describe('constat NC-002b : role mis en cache sur la connexion temps reel', () => {
  it('un administrateur retrograde perd ses droits sur sa connexion deja ouverte', async () => {
    const h = await startHarness();
    try {
      const root = await createAdmin(h, 'root');
      const adm2 = await createUser(h, root.token, 'adm2');
      await api(h, 'PATCH', `/api/users/${adm2.id}`, { token: root.token, body: { role: 'admin' } });
      const login = await api(h, 'POST', '/api/auth/login', { body: { identifier: 'adm2', password: PASSWORD } });
      const d = new FakeDevice(); await d.pair(h, root.token, 'Cible');
      await api(h, 'POST', `/api/devices/${d.deviceId}/approve`, { token: root.token, body: {} });
      const ws = new WebSocket(h.wsBase + '/ws/controller'); const msgs: any[] = [];
      ws.on('message', (r) => msgs.push(JSON.parse(r.toString())));
      await new Promise<void>((res) => ws.once('open', () => res()));
      ws.send(JSON.stringify({ type: 'auth', token: login.body.accessToken }));
      expect(await until(() => msgs.some((m) => m.type === 'ready'))).toBe(true);
      ws.send(JSON.stringify({ type: 'command', reqId: '1', deviceId: d.deviceId, cmd: 'playback.pause', payload: {} }));
      expect(await until(() => msgs.some((m) => m.type === 'command.result' && m.reqId === '1'))).toBe(true);
      expect(msgs.find((m) => m.reqId === '1').ok).toBe(true);
      await api(h, 'PATCH', `/api/users/${adm2.id}`, { token: root.token, body: { role: 'user' } });
      ws.send(JSON.stringify({ type: 'command', reqId: '2', deviceId: d.deviceId, cmd: 'playback.pause', payload: {} }));
      expect(await until(() => msgs.some((m) => m.type === 'command.result' && m.reqId === '2'))).toBe(true);
      expect(msgs.find((m) => m.reqId === '2').ok).toBe(false);
      ws.close();
    } finally { await h.stop(); }
  });
});

describe('matrice exhaustive permission x commande', () => {
  it('chaque commande exige exactement sa permission : refusee sans elle (403), acceptee avec elle', async () => {
    const { COMMANDS } = await import('../src/protocol.js');
    const h = await startHarness();
    try {
      const root = await createAdmin(h, 'root');
      const d = new FakeDevice();
      await d.pair(h, root.token, 'Matrice', ['music.control', 'music.send', 'device.status', 'screen.view', 'screen.control', 'files.manage']);
      await api(h, 'POST', `/api/devices/${d.deviceId}/approve`, { token: root.token, body: { caps: ['music.control', 'music.send', 'device.status', 'screen.view', 'screen.control', 'files.manage'] } });
      const u = await createUser(h, root.token, 'limite');
      const ALL = ['music.control', 'music.send', 'device.status', 'screen.view', 'screen.control', 'files.manage'] as const;
      const types = (Object.keys(COMMANDS) as (keyof typeof COMMANDS)[]).filter((t) => t !== 'device.revoked'); // reservee au serveur
      expect(types.length).toBeGreaterThanOrEqual(13);
      for (const type of types) {
        const needed = COMMANDS[type].perm;
        // tout sauf la permission requise : refuse
        await api(h, 'PUT', `/api/devices/${d.deviceId}/grants/${u.id}`, { token: root.token, body: { perms: ALL.filter((p) => p !== needed) } });
        const denied = await api(h, 'POST', `/api/devices/${d.deviceId}/commands`, { token: u.token, body: { type, payload: {} } });
        expect(denied.status, `${type} sans ${needed}`).toBe(403);
        // uniquement la permission requise : la permission passe (400 = charge utile vide invalide, jamais 403/404)
        await api(h, 'PUT', `/api/devices/${d.deviceId}/grants/${u.id}`, { token: root.token, body: { perms: [needed] } });
        const allowed = await api(h, 'POST', `/api/devices/${d.deviceId}/commands`, { token: u.token, body: { type, payload: {} } });
        expect([202, 400], `${type} avec ${needed}`).toContain(allowed.status);
      }
      // sans aucun droit : l'appareil n'existe pas pour lui
      await api(h, 'DELETE', `/api/devices/${d.deviceId}/grants/${u.id}`, { token: root.token });
      expect((await api(h, 'POST', `/api/devices/${d.deviceId}/commands`, { token: u.token, body: { type: 'playback.pause' } })).status).toBe(404);
    } finally { await h.stop(); }
  });
});
