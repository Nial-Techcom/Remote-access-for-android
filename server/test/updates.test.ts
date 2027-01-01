import { existsSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { VERSION } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { isOlder, UpdateService } from '../src/updates.js';
import { api, createAdmin, createUser, startHarness, type Harness } from './helpers.js';

let h: Harness;
afterEach(async () => { await h.stop(); });

async function setup(url = 'https://maj.test') {
  const calls: { path: string; body: any }[] = [];
  const st = { latest: '99.0.0', alerts: 'off', status: 200 };
  const updateFetch = (async (u: string, init: RequestInit) => {
    const path = new URL(u).pathname.replace('/api/v1/control/', '');
    calls.push({ path, body: JSON.parse(String(init.body)) });
    if (st.status !== 200) return new Response('{}', { status: st.status });
    if (path === 'subscribe') st.alerts = 'pending';
    if (path === 'unsubscribe') st.alerts = 'off';
    return Response.json({ latest: st.latest, updateAvailable: true, alerts: st.alerts });
  }) as unknown as typeof fetch;
  h = await startHarness({ updateServerUrl: url }, { updateFetch });
  const admin = (await createAdmin(h)).token;
  const user = (await createUser(h, admin, 'lea')).token;
  return { calls, st, admin, user, status: join(h.dir, 'update-status'), request: join(h.dir, 'update-request') };
}

describe('mises a jour', () => {
  it('ne transmet que la version tant que les alertes ne sont pas activees', async () => {
    const s = await setup();
    const r = await api(h, 'POST', '/api/updates/check', { token: s.user });
    expect(r.body).toMatchObject({ version: VERSION, latest: '99.0.0', updateAvailable: true, adminNotified: false });
    expect(s.calls).toEqual([{ path: 'check', body: { version: VERSION } }]);
    expect((await api(h, 'POST', '/api/updates/check')).status).toBe(401);
  });

  it('alertes : activation, confirmation, demande d\'un utilisateur, desinscription par e-mail', async () => {
    const s = await setup();
    expect((await api(h, 'PUT', '/api/updates/alerts', { token: s.user, body: { email: 'a@b.fr' } })).status).toBe(403);
    expect((await api(h, 'PUT', '/api/updates/alerts', { token: s.admin, body: { email: 'pas-une-adresse' } })).status).toBe(400);
    expect((await api(h, 'PUT', '/api/updates/alerts', { token: s.admin, body: { email: 'a@b.fr' } })).body).toEqual({ alerts: 'pending' });
    const sent = s.calls[0]!.body;
    expect(sent).toMatchObject({ email: 'a@b.fr', version: VERSION });
    expect(sent.installationId).toMatch(/^[0-9a-f-]{36}$/); expect(sent.secret).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(statSync(join(h.dir, 'updates.json')).mode & 0o777).toBe(0o600);
    s.st.alerts = 'active';
    expect((await api(h, 'POST', '/api/updates/check', { token: s.user })).body.adminNotified).toBe(true);
    expect(s.calls.at(-1)!.body).toMatchObject({ requested: true, secret: sent.secret });
    // ni l'adresse ni le secret ne sortent vers un simple utilisateur ; le secret ne sort jamais
    const u = JSON.stringify((await api(h, 'GET', '/api/updates', { token: s.user })).body);
    expect(u).not.toContain('a@b.fr');
    const a = await api(h, 'GET', '/api/updates', { token: s.admin });
    expect(a.body).toMatchObject({ alerts: 'active', email: 'a@b.fr' }); expect(JSON.stringify(a.body)).not.toContain(sent.secret);
    // l'abonnement survit a un redemarrage
    expect(new UpdateService({ version: VERSION, serverUrl: '', dataDir: h.dir, statusFile: s.status }).alerts).toBe('active');
    s.st.alerts = 'off';
    await api(h, 'POST', '/api/updates/check', { token: s.admin });
    expect((await api(h, 'GET', '/api/updates', { token: s.admin })).body).toMatchObject({ alerts: 'off', email: null });
  });

  it('arret des alertes depuis les parametres ; adresse du createur proposee', async () => {
    const s = await setup();
    h.ctx.db.prepare("UPDATE users SET email = 'createur@b.fr' WHERE username = 'admin'").run();
    expect((await api(h, 'GET', '/api/updates', { token: s.admin })).body.suggestedEmail).toBe('createur@b.fr');
    await api(h, 'PUT', '/api/updates/alerts', { token: s.admin, body: { email: 'a@b.fr' } });
    expect((await api(h, 'DELETE', '/api/updates/alerts', { token: s.admin })).status).toBe(204);
    expect(s.calls.at(-1)!.path).toBe('unsubscribe');
    expect(readFileSync(join(h.dir, 'updates.json'), 'utf8')).not.toContain('a@b.fr');
  });

  it('mise a jour depuis la page : seulement si activee par root, disponible, et par un administrateur', async () => {
    const s = await setup();
    const apply = (token: string) => api(h, 'POST', '/api/updates/apply', { token });
    expect((await apply(s.user)).status).toBe(403);
    const no = await apply(s.admin);
    expect(no.status).toBe(409); expect(no.body.error).toContain('/opt/nial-control/current/scripts/update.sh');
    expect(existsSync(s.request)).toBe(false);
    writeFileSync(s.status, '{"state":"ready","ts":1}');
    s.st.latest = VERSION; expect((await apply(s.admin)).status).toBe(409);
    s.st.latest = '99.0.0'; expect((await apply(s.admin)).status).toBe(202);
    expect(readFileSync(s.request, 'utf8')).toBe('');
    expect((await api(h, 'GET', '/api/updates', { token: s.admin })).body.apply.state).toBe('requested');
    expect((await apply(s.admin)).status).toBe(409);
  });

  it('serveur de mises a jour en panne, reponse invalide ou desactive : message clair, rien ne casse', async () => {
    const s = await setup();
    s.st.status = 500; expect((await api(h, 'POST', '/api/updates/check', { token: s.user })).status).toBe(424);
    s.st.status = 429; expect((await api(h, 'POST', '/api/updates/check', { token: s.user })).status).toBe(429);
    s.st.status = 503; expect((await api(h, 'PUT', '/api/updates/alerts', { token: s.admin, body: { email: 'a@b.fr' } })).body.error).toContain('Aucun serveur mail');
    s.st.status = 424; expect((await api(h, 'PUT', '/api/updates/alerts', { token: s.admin, body: { email: 'a@b.fr' } })).body.error).toContain('confirmation');
    s.st.status = 200; s.st.latest = '<b>1</b>'; expect((await api(h, 'POST', '/api/updates/check', { token: s.user })).status).toBe(424);
    await h.stop();
    const off = await setup('');
    expect((await api(h, 'POST', '/api/updates/check', { token: off.user })).status).toBe(409); expect(off.calls).toHaveLength(0);
  });

  it('liaison : perdue puis maintenance apres 72 h, tout reprend au retour', async () => {
    const s = await setup(), H = 3600_000, u = h.ctx.updates as any;
    const code = async (path: string, token = s.user) => (await api(h, 'GET', path, { token })).status;
    const notice = async () => (await api(h, 'GET', '/api/notice', { token: s.user })).body;
    expect((await api(h, 'GET', '/api/notice')).status).toBe(401);
    await u.beat(); expect((await notice()).link).toMatchObject({ state: 'connected', maintenance: false });
    s.st.status = 521; // page d'erreur de Cloudflare
    u.lastContact = Date.now() - 71 * H;
    for (let i = 0; i < 4; i++) await u.beat();
    expect(await notice()).toMatchObject({ maintenance: null, link: { state: 'lost', maintenance: false } });
    expect(await code('/api/devices')).toBe(200);
    u.lastContact = Date.now() - 73 * H;
    const blocked = await api(h, 'GET', '/api/devices', { token: s.user });
    expect(blocked.status).toBe(503); expect(blocked.body).toMatchObject({ maintenance: true }); expect(blocked.body.error).toContain('maintenance');
    for (const p of ['/api/library/playlists', '/s/abc', '/api/devices?x=/api/health', '/api/healthx']) expect(await code(p), p).toBe(503);
    for (const p of ['/', '/ui/app.js', '/api/health', '/api/auth/me', '/api/updates', '/api/client-versions']) expect(await code(p), p).toBe(200);
    for (const p of ['/api/status', '/api/users', '/api/audit']) expect(await code(p, s.admin), p).toBe(200);
    expect((await notice()).maintenance).toContain('72 heures');
    s.st.status = 200;
    await api(h, 'POST', '/api/updates/check', { token: s.user }); // un simple clic suffit
    expect((await notice()).link.state).toBe('connected'); expect(await code('/api/devices')).toBe(200);
  });

  it('liaison : la date du dernier contact survit au redemarrage, et un seul echec ne suffit pas apres un long arret', async () => {
    await setup(); let now = 1_800_000_000_000, up = true;
    const make = (serverUrl = 'https://maj.test') => new UpdateService({ version: '0.1.0', serverUrl, dataDir: h.dir, statusFile: '/x', now: () => now, fetchImpl: (async () => { if (!up) throw new TypeError('x'); return Response.json({ error: 'version inconnue', notice: { id: 'n1', level: 'info', title: 'T', message: 'M' } }, { status: 503 }); }) as typeof fetch });
    writeFileSync(join(h.dir, 'license-link.json'), JSON.stringify({ lastContactAt: now }));
    let u = make(); await u.beat();
    expect(u.link().state).toBe('connected'); expect(u.notice?.title).toBe('T'); // 503 du serveur lui-meme : joignable
    now += 100 * 3600_000; up = false; u = make();
    expect(u.link()).toMatchObject({ state: 'unknown', maintenance: false });
    await u.beat(); await u.beat(); expect(u.link().maintenance).toBe(false);
    expect(await u.beat()).toBe(60_000); expect(u.link().maintenance).toBe(true);
    up = true; await u.beat(); expect(u.link().maintenance).toBe(false);
    // adresse vide : jamais de contact, donc maintenance apres 72 h aussi
    now += 73 * 3600_000; const off = make(''); for (let i = 0; i < 3; i++) await off.beat(); expect(off.link().maintenance).toBe(true);
  });

  it('compare les versions et refuse un serveur de mises a jour sans HTTPS', async () => {
    await setup();
    expect([isOlder('0.1.9', '0.1.10'), isOlder('0.2.0', '0.1.9'), isOlder('0.2.0', '0.2.0'), isOlder('0.2.0-rc.1', '0.2.0')]).toEqual([true, false, false, true]);
    const env = { PUBLIC_URL: 'https://n.example.org', DATA_DIR: h.dir, NAVIDROME_URL: 'http://127.0.0.1:4533', NAVIDROME_USER: 'u', NAVIDROME_PASSWORD: 'p', RELAY_ENABLED: '1' };
    expect(loadConfig(env).updateServerUrl).toBe('https://lcsinfra.nial-tech.com');
    expect(loadConfig({ ...env, UPDATE_SERVER_URL: '' }).updateServerUrl).toBe('');
    expect(() => loadConfig({ ...env, UPDATE_SERVER_URL: 'http://x.org' })).toThrow();
  });
});
