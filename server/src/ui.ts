/**
 * Page web d'administration minimale, servie par le serveur lui-meme (aucune ressource externe).
 * Elle sert surtout a verifier que l'API fonctionne et a gerer les appareils. Les jetons restent en memoire de la page
 * (jamais dans le stockage du navigateur) ; tout le texte venant du serveur est insere avec textContent (pas d'injection HTML).
 * Politique de securite : aucun script en ligne, uniquement les fichiers de ce serveur.
 */
export const UI_CSP = "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";

export const UI_HTML = `<!doctype html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>NIAL CONTROL</title>
<link rel="stylesheet" href="/ui/app.css">
</head>
<body>
<header>
  <h1>NIAL CONTROL</h1>
  <span id="health" class="chip">API : vérification…</span>
</header>
<main>
  <section id="login" hidden>
    <h2>Connexion administrateur</h2>
    <form id="loginForm" autocomplete="on">
      <label>Identifiant <input id="user" name="username" autocomplete="username" required></label>
      <label>Mot de passe <input id="pass" name="password" type="password" autocomplete="current-password" required></label>
      <button type="submit">Se connecter</button>
      <p id="loginError" class="error"></p>
    </form>
    <p class="hint">Pour piloter la musique, utilisez l'application Controller. Cette page sert à vérifier le serveur et à gérer les appareils.</p>
  </section>
  <section id="panel" hidden>
    <div class="bar"><span id="who"></span><button id="logout" type="button">Déconnexion</button></div>
    <h2>Serveur</h2>
    <dl id="server"></dl>
    <h2>Ajouter un téléphone</h2>
    <form id="pairForm">
      <input id="pairName" placeholder="Nom de l'appareil (ex. Salon)" maxlength="60" required>
      <button type="submit">Créer un code</button>
    </form>
    <p id="pairResult"></p>
    <h2>Appareils</h2>
    <div id="devices"></div>
    <p id="panelError" class="error"></p>
  </section>
</main>
<script src="/ui/app.js"></script>
</body>
</html>
`;

export const UI_CSS = `
:root { color-scheme: dark; --bg:#12151b; --card:#1b2029; --fg:#e8ecf3; --mut:#9aa4b5; --ok:#3ecf8e; --ko:#ff6b6b; --acc:#4f8cff; }
* { box-sizing: border-box; }
body { margin:0; font:16px/1.45 system-ui, sans-serif; background:var(--bg); color:var(--fg); }
header { display:flex; align-items:center; justify-content:space-between; gap:12px; padding:14px 16px; border-bottom:1px solid #262c38; }
h1 { font-size:18px; margin:0; letter-spacing:.08em; }
h2 { font-size:15px; margin:24px 0 8px; color:var(--mut); text-transform:uppercase; letter-spacing:.06em; }
main { max-width:760px; margin:0 auto; padding:8px 16px 40px; }
.chip { padding:4px 10px; border-radius:999px; background:#262c38; font-size:13px; }
.chip.ok { background:#12392b; color:var(--ok); } .chip.ko { background:#401d1d; color:var(--ko); }
form { display:flex; flex-direction:column; gap:10px; max-width:420px; }
#pairForm { flex-direction:row; max-width:none; }
label { display:flex; flex-direction:column; gap:4px; color:var(--mut); font-size:14px; }
input { padding:10px; border-radius:8px; border:1px solid #333b4b; background:var(--card); color:var(--fg); font-size:16px; }
#pairForm input { flex:1; }
button { padding:10px 14px; border:0; border-radius:8px; background:var(--acc); color:#fff; font-size:15px; cursor:pointer; }
button.sec { background:#2b3342; } button.danger { background:#7a2b2b; }
.bar { display:flex; align-items:center; justify-content:space-between; margin-top:12px; }
.error { color:var(--ko); min-height:1.2em; } .hint { color:var(--mut); font-size:14px; }
dl { display:grid; grid-template-columns:auto 1fr; gap:6px 16px; background:var(--card); padding:12px 14px; border-radius:10px; margin:0; }
dt { color:var(--mut); } dd { margin:0; } .okc { color:var(--ok); }
.dev { background:var(--card); border-radius:10px; padding:12px 14px; margin-bottom:10px; }
.dev .top { display:flex; justify-content:space-between; align-items:center; gap:8px; flex-wrap:wrap; }
.dev .name { font-weight:600; } .dev .meta { color:var(--mut); font-size:14px; margin-top:4px; }
.dev .acts { display:flex; gap:8px; margin-top:10px; }
.code { font:700 28px/1.2 ui-monospace, monospace; letter-spacing:.15em; color:var(--acc); }
`;

export const UI_JS = `
(function () {
  'use strict';
  var $ = function (id) { return document.getElementById(id); };
  var access = null, refresh = null, me = null, refreshing = null, timer = null;

  function el(tag, text, cls) { var e = document.createElement(tag); if (text !== undefined && text !== null) e.textContent = String(text); if (cls) e.className = cls; return e; }

  async function raw(method, path, body, token) {
    var h = { 'accept': 'application/json' };
    if (token) h['authorization'] = 'Bearer ' + token;
    var opt = { method: method, headers: h, cache: 'no-store', credentials: 'omit' };
    if (body !== undefined) { h['content-type'] = 'application/json'; opt.body = JSON.stringify(body); }
    var r = await fetch(path, opt);
    var data = null;
    try { data = await r.json(); } catch (e) { data = null; }
    if (!r.ok) { var err = new Error((data && data.error) || ('Erreur ' + r.status)); err.status = r.status; throw err; }
    return data;
  }

  function doRefresh() {
    if (!refresh) return Promise.reject(Object.assign(new Error('Session expirée'), { status: 401 }));
    if (!refreshing) {
      refreshing = raw('POST', '/api/auth/refresh', { refreshToken: refresh }).then(function (t) {
        access = t.accessToken; refresh = t.refreshToken;
      }).finally(function () { refreshing = null; });
    }
    return refreshing;
  }

  async function api(method, path, body) {
    try { return await raw(method, path, body, access); }
    catch (e) {
      if (e.status !== 401) throw e;
      await doRefresh();
      return raw(method, path, body, access);
    }
  }

  function setHealth(ok) {
    var c = $('health');
    c.textContent = ok ? 'API : en ligne ✓' : 'API : injoignable ✗';
    c.className = 'chip ' + (ok ? 'ok' : 'ko');
  }
  async function checkHealth() {
    try { var h = await raw('GET', '/api/health'); setHealth(h && h.status === 'ok'); }
    catch (e) { setHealth(false); }
  }

  function fmtUptime(s) { if (s < 90) return s + ' s'; if (s < 5400) return Math.round(s / 60) + ' min'; if (s < 172800) return Math.round(s / 3600) + ' h'; return Math.round(s / 86400) + ' j'; }

  async function renderServer() {
    var dl = $('server'); dl.textContent = '';
    function row(k, v, cls) { dl.appendChild(el('dt', k)); var d = el('dd', v, cls); dl.appendChild(d); }
    try {
      var s = await api('GET', '/api/status');
      row('Version', s.version);
      row('Démarré depuis', fmtUptime(s.uptimeSec));
      row('Navidrome', s.navidrome ? 'joignable ✓' : 'INJOIGNABLE ✗ (vérifiez NAVIDROME_URL, l\\'utilisateur et le mot de passe)', s.navidrome ? 'okc' : 'error');
      row('Appareils connectés', s.connectedDevices);
      row('Controllers connectés', s.connectedControllers);
      row('Relais audio', s.relayEnabled ? 'activé' : 'désactivé');
    } catch (e) { row('État', e.status === 403 ? 'réservé aux administrateurs' : e.message, 'error'); }
  }

  function batteryText(b) { return b ? Math.round(b.level * 100) + ' %' + (b.charging ? ' ⚡' : '') : null; }

  async function renderDevices() {
    var box = $('devices');
    var list;
    try { list = (await api('GET', '/api/devices')).devices; }
    catch (e) { $('panelError').textContent = e.message; return; }
    $('panelError').textContent = '';
    box.textContent = '';
    if (!list.length) { box.appendChild(el('p', 'Aucun appareil. Créez un code ci-dessus, puis saisissez-le dans l\\'application Client du téléphone.', 'hint')); return; }
    list.forEach(function (d) {
      var card = el('div', null, 'dev');
      var top = el('div', null, 'top');
      top.appendChild(el('span', d.name, 'name'));
      var pending = d.status === 'pending';
      top.appendChild(el('span', pending ? 'En attente de validation' : (d.online ? 'En ligne' : 'Hors ligne'), 'chip ' + (d.online ? 'ok' : '')));
      card.appendChild(top);
      var st = d.state || {}, parts = [];
      if (st.battery) parts.push('Batterie ' + batteryText(st.battery));
      if (st.output) parts.push((st.output.type === 'bluetooth' ? 'Bluetooth : ' : 'Sortie : ') + st.output.name);
      if (st.network) parts.push('Réseau ' + st.network.type);
      if (st.playback && st.playback.title) parts.push((st.playback.status === 'playing' ? '▶ ' : '⏸ ') + st.playback.title + (st.playback.artist ? ' — ' + st.playback.artist : ''));
      if (st.appVersion) parts.push('App ' + st.appVersion);
      if (parts.length) card.appendChild(el('div', parts.join(' · '), 'meta'));
      var acts = el('div', null, 'acts');
      if (pending) {
        var ok = el('button', 'Valider'); ok.type = 'button';
        ok.onclick = async function () { try { await api('POST', '/api/devices/' + encodeURIComponent(d.id) + '/approve', {}); refreshAll(); } catch (e) { $('panelError').textContent = e.message; } };
        acts.appendChild(ok);
      }
      var rev = el('button', 'Révoquer', 'danger'); rev.type = 'button';
      rev.onclick = async function () {
        if (!confirm('Révoquer « ' + d.name + ' » ? Il sera déconnecté immédiatement et ses données locales effacées.')) return;
        try { await api('POST', '/api/devices/' + encodeURIComponent(d.id) + '/revoke'); refreshAll(); } catch (e) { $('panelError').textContent = e.message; }
      };
      acts.appendChild(rev);
      card.appendChild(acts);
      box.appendChild(card);
    });
  }

  function refreshAll() { renderServer(); renderDevices(); }

  function show(loggedIn) {
    $('login').hidden = loggedIn; $('panel').hidden = !loggedIn;
    if (timer) { clearInterval(timer); timer = null; }
    if (loggedIn) { refreshAll(); timer = setInterval(function () { if (!document.hidden) refreshAll(); }, 5000); }
  }

  $('loginForm').addEventListener('submit', async function (ev) {
    ev.preventDefault(); $('loginError').textContent = '';
    try {
      var r = await raw('POST', '/api/auth/login', { identifier: $('user').value.trim(), password: $('pass').value });
      access = r.accessToken; refresh = r.refreshToken; me = r.user;
      $('pass').value = '';
      $('who').textContent = 'Connecté : ' + me.username + ' (' + me.role + ')';
      show(true);
    } catch (e) { $('loginError').textContent = e.message; }
  });

  $('logout').addEventListener('click', async function () {
    try { await api('POST', '/api/auth/logout'); } catch (e) { /* déjà expirée */ }
    access = null; refresh = null; me = null; $('pairResult').textContent = ''; show(false);
  });

  $('pairForm').addEventListener('submit', async function (ev) {
    ev.preventDefault();
    var out = $('pairResult'); out.textContent = '';
    try {
      var r = await api('POST', '/api/pairing/codes', { name: $('pairName').value.trim() });
      out.appendChild(el('span', r.code, 'code'));
      out.appendChild(el('div', 'Valable 10 minutes, à usage unique. Saisissez-le dans l\\'application Client, puis cliquez sur « Valider » ici.', 'hint'));
      $('pairName').value = '';
      setTimeout(renderDevices, 1500);
    } catch (e) { out.textContent = e.message; out.className = 'error'; }
  });

  checkHealth(); setInterval(checkHealth, 10000);
  show(false);
})();
`;
