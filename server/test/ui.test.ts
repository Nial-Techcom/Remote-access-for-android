import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { Script } from 'node:vm';
import { createAdmin, startHarness, type Harness } from './helpers.js';

describe('page web d\'administration', () => {
  let h: Harness;
  beforeAll(async () => { h = await startHarness(); });
  afterAll(async () => { await h.stop(); });

  it('sert la page, son script et sa feuille de style, sans les mettre en cache', async () => {
    for (const [path, type] of [['/', 'text/html'], ['/ui/app.js', 'text/javascript'], ['/ui/app.css', 'text/css']] as const) {
      const r = await fetch(h.base + path);
      expect(r.status, path).toBe(200);
      expect(r.headers.get('content-type'), path).toContain(type);
      expect(r.headers.get('cache-control'), path).toContain('no-store');
    }
  });

  it('politique de securite stricte : pas de script en ligne, aucune ressource externe, pas d\'iframe', async () => {
    const r = await fetch(h.base + '/');
    const csp = r.headers.get('content-security-policy') ?? '';
    expect(csp).toContain("script-src 'self'");
    expect(csp).toContain("default-src 'none'");
    expect(csp).toContain("frame-ancestors 'none'");
    expect(csp).not.toContain('unsafe-inline');
    expect(csp).not.toContain('unsafe-eval');
    const html = await r.text();
    expect(html).not.toMatch(/<script(?![^>]*\bsrc=)/i);   // aucun <script> sans src
    expect(html).not.toMatch(/\son[a-z]+\s*=/i);            // aucun gestionnaire en ligne
    expect(html).not.toMatch(/https?:\/\//i);               // aucune ressource externe
  });

  it('le script est syntaxiquement valide et n\'injecte jamais de HTML (textContent uniquement)', async () => {
    const js = await (await fetch(h.base + '/ui/app.js')).text();
    expect(() => new Script(js)).not.toThrow();
    expect(js).not.toMatch(/innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function/);
    expect(js).not.toMatch(/localStorage|sessionStorage|document\.cookie/);   // jetons gardes en memoire seulement
  });

  it('chaque element utilise par le script existe dans la page', async () => {
    const html = await (await fetch(h.base + '/')).text();
    const js = await (await fetch(h.base + '/ui/app.js')).text();
    const ids = new Set([...js.matchAll(/\$\('([A-Za-z-]+)'\)/g)].map((m) => m[1]!));
    expect(ids.size).toBeGreaterThan(20);
    for (const id of ids) expect(html, id).toContain(`id="${id}"`);
    for (const t of ['devices', 'users', 'audit', 'server']) { expect(html).toContain(`data-tab="${t}"`); expect(html).toContain(`id="tab-${t}"`); }
  });

  it('la page ne donne acces a aucune donnee sans connexion', async () => {
    await createAdmin(h, 'admin');
    expect((await fetch(h.base + '/api/devices')).status).toBe(401);
    expect((await fetch(h.base + '/api/status')).status).toBe(401);
  });
});
