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
  <h1>NIAL Control</h1>
  <div class="chips"><span id="link" class="chip" role="status" hidden></span><span id="health" class="chip" role="status">Vérification…</span></div>
</header>
<main>
  <section id="login" hidden>
    <h2>Administration</h2>
    <p class="hint">Gérez ici les téléphones, les comptes et le serveur. Pour piloter la musique, utilisez l'application NIAL Controller.</p>
    <form id="loginForm" autocomplete="on">
      <label>Identifiant <input id="user" name="username" autocomplete="username" required></label>
      <label>Mot de passe <input id="pass" name="password" type="password" autocomplete="current-password" required></label>
      <button type="submit">Se connecter</button>
      <p id="loginError" class="error" role="alert"></p>
    </form>
    <details>
      <summary>Mot de passe oublié</summary>
      <p class="hint">Demandez un jeton de réinitialisation à un administrateur.</p>
      <form id="resetForm" autocomplete="off">
        <label>Jeton <input id="resetToken" maxlength="200" autocomplete="off" required></label>
        <label>Nouveau mot de passe (12 caractères minimum) <input id="resetPass" type="password" minlength="12" maxlength="256" autocomplete="new-password" required></label>
        <button type="submit" class="sec">Changer le mot de passe</button>
        <p id="resetResult" role="status"></p>
      </form>
    </details>
  </section>
  <section id="panel" hidden>
    <div class="bar">
      <nav id="tabs" aria-label="Sections">
        <button type="button" data-tab="devices">Téléphones</button>
        <button type="button" data-tab="users" class="admin">Comptes</button>
        <button type="button" data-tab="audit" class="admin">Journal</button>
        <button type="button" data-tab="server">Paramètres</button>
      </nav>
      <div class="me"><span id="who"></span><button id="logout" type="button" class="sec">Se déconnecter</button></div>
    </div>
    <p id="linkWarn" class="warnbox" role="alert" hidden></p>
    <p id="panelError" class="error" role="alert"></p>

    <div id="tab-devices" hidden>
      <form id="pairForm" class="inline">
        <label>Ajouter un téléphone <input id="pairName" placeholder="Salon" maxlength="60" required></label>
        <button type="submit">Créer un code</button>
      </form>
      <div id="pairResult" role="status"></div>
      <div id="devices" class="grid"></div>
    </div>

    <div id="tab-users" hidden>
      <form id="userForm" class="inline" autocomplete="off">
        <label>Identifiant <input id="newUser" minlength="3" maxlength="40" pattern="[A-Za-z0-9._\\-]+" title="Lettres sans accent, chiffres, point, tiret et _" autocomplete="off" required></label>
        <label>Mot de passe (12 caractères minimum) <input id="newPass" type="password" minlength="12" maxlength="256" autocomplete="new-password" required></label>
        <label>Rôle <select id="newRole"><option value="user">Utilisateur</option><option value="admin">Administrateur</option></select></label>
        <button type="submit">Créer le compte</button>
      </form>
      <div id="userResult" role="status"></div>
      <div id="users" class="list"></div>
    </div>

    <div id="tab-audit" hidden>
      <div class="scroll"><table>
        <thead><tr><th>Date</th><th>Événement</th><th>Auteur</th><th>Cible</th><th>Adresse IP</th></tr></thead>
        <tbody id="audit"></tbody>
      </table></div>
      <button id="auditMore" type="button" class="sec">Afficher plus ancien</button>
    </div>

    <div id="tab-server" hidden>
      <div class="result update">
        <h3>Mise à jour</h3>
        <p id="upText" role="status"></p>
        <div class="acts">
          <button id="upApply" type="button" hidden>Mettre à jour maintenant</button>
          <button id="upCheck" type="button" class="sec">Vérifier les mises à jour</button>
        </div>
        <div id="upManual" hidden>
          <p class="hint">Sur le serveur, en root :</p>
          <code id="upCmd" class="cmd"></code>
          <p id="upEnable" class="hint">Pour activer le bouton « Mettre à jour maintenant » sur cette page, lancez une fois <code id="upEnableCmd"></code></p>
        </div>
      </div>
      <div id="alertBox" class="result update" hidden>
        <h3>Alerte par e-mail</h3>
        <p id="alertText" role="status"></p>
        <form id="alertForm" class="inline">
          <label>Adresse de l'administrateur <input id="alertEmail" type="email" maxlength="254" autocomplete="email" required></label>
          <button type="submit">Activer les alertes</button>
        </form>
        <button id="alertOff" type="button" class="sec" hidden>Arrêter les alertes</button>
        <p class="hint">L'adresse est transmise au serveur de mises à jour NIAL, uniquement pour envoyer ces alertes.</p>
      </div>
      <dl id="server"></dl>
    </div>
  </section>
</main>
<dialog id="popup" aria-labelledby="popupTitle">
  <h3 id="popupTitle"></h3>
  <p id="popupText"></p>
  <button id="popupClose" type="button">Compris</button>
</dialog>
<script src="/ui/app.js"></script>
</body>
</html>
`;

/** Memes couleurs que le Controller (apps/controller/lib/theme.dart). */
export const UI_CSS = `
:root { color-scheme: dark; --bg:#0e1416; --card:#162023; --up:#1f2c30; --line:#2a393d; --fg:#eaf1ef; --mut:#9db0ae; --acc:#ffb454; --on-acc:#2a1900; --ok:#5bd6a4; --ko:#ff8674; }
* { box-sizing: border-box; }
[hidden] { display: none !important; }
body { margin:0; font:16px/1.5 system-ui, sans-serif; background:var(--bg); color:var(--fg); }
header { display:flex; align-items:center; justify-content:space-between; gap:12px; max-width:1080px; margin:0 auto; padding:20px 20px 12px; }
h1 { font-size:20px; margin:0; letter-spacing:-.02em; }
h2 { font-size:30px; line-height:1.2; margin:0 0 8px; letter-spacing:-.02em; }
main { max-width:1080px; margin:0 auto; padding:0 20px 48px; }
#login { max-width:400px; margin:10vh auto 0; }
.chip { display:inline-block; padding:3px 10px; border-radius:999px; background:var(--up); color:var(--mut); font-size:13px; white-space:nowrap; }
.chip.ok { color:var(--ok); } .chip.ko { color:var(--ko); } .chip.wait { color:var(--acc); }
form { display:flex; flex-direction:column; gap:14px; margin-top:24px; }
form.inline { flex-flow:row wrap; align-items:flex-end; gap:12px; margin:0 0 20px; }
form.inline label { flex:1 1 200px; }
label { display:flex; flex-direction:column; gap:6px; color:var(--mut); font-size:14px; }
input, select { width:100%; min-height:46px; padding:10px 12px; border-radius:12px; border:1px solid transparent; background:var(--up); color:var(--fg); font:inherit; }
button { min-height:46px; padding:10px 18px; border:0; border-radius:12px; background:var(--acc); color:var(--on-acc); font:inherit; font-weight:600; cursor:pointer; }
button:hover { filter:brightness(1.08); }
button:disabled { opacity:.5; cursor:default; }
button.sec { background:var(--up); color:var(--fg); font-weight:500; } button.danger { background:transparent; color:var(--ko); font-weight:500; box-shadow:inset 0 0 0 1px var(--line); }
.acts button { min-height:38px; padding:6px 14px; font-size:14px; }
:focus-visible { outline:2px solid var(--acc); outline-offset:2px; }
.bar { display:flex; flex-wrap:wrap-reverse; align-items:center; justify-content:space-between; gap:0 12px; border-bottom:1px solid var(--line); margin-bottom:20px; }
#panelError { margin-bottom:16px; }
nav { display:flex; }
nav button { background:none; color:var(--mut); border-radius:0; font-weight:500; white-space:nowrap; border-bottom:3px solid transparent; outline-offset:-2px; }
nav button[aria-current] { color:var(--acc); border-color:var(--acc); }
.me { display:flex; align-items:center; gap:12px; color:var(--mut); font-size:14px; }
.me button { min-height:38px; padding:6px 14px; font-size:14px; }
.error { color:var(--ko); margin:0; } .error:empty { display:none; } .hint { color:var(--mut); }
.grid { display:grid; grid-template-columns:repeat(auto-fill, minmax(min(100%, 320px), 1fr)); gap:14px; }
.list { display:grid; gap:10px; }
.card { background:var(--card); border-radius:16px; padding:16px; display:flex; flex-direction:column; gap:10px; min-width:0; }
.list .card { flex-flow:row wrap; align-items:center; justify-content:space-between; }
.top { display:flex; justify-content:space-between; align-items:center; gap:10px; }
.name { font-weight:650; overflow-wrap:anywhere; }
.now { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; color:var(--mut); } .now.on { color:var(--acc); }
.meta { color:var(--mut); font-size:14px; }
.acts { display:flex; flex-wrap:wrap; gap:8px; margin-top:auto; }
.result { background:var(--card); border-radius:16px; padding:16px; margin-bottom:20px; }
.chips { display:flex; flex-wrap:wrap; justify-content:flex-end; gap:8px; }
.warnbox { margin:0 0 16px; padding:12px 16px; border-radius:12px; background:var(--card); color:var(--acc); } .warnbox.stop { color:var(--ko); }
dialog { width:min(480px, calc(100% - 32px)); padding:24px; border:0; border-radius:16px; background:var(--card); color:var(--fg); } dialog::backdrop { background:rgba(0,0,0,.65); }
#popupText { margin:0 0 20px; white-space:pre-wrap; overflow-wrap:anywhere; }
.update { max-width:640px; } .update > :first-child { margin-top:0; } .update > :last-child { margin-bottom:0; } h3 { font-size:18px; margin:0 0 8px; }
code { overflow-wrap:anywhere; } .cmd { display:block; padding:12px; border-radius:10px; background:var(--bg); color:var(--acc); }
.code { display:block; font:700 32px/1.3 ui-monospace, monospace; letter-spacing:.14em; color:var(--acc); overflow-wrap:anywhere; }
.code.long { font-size:16px; letter-spacing:0; }
dl { display:grid; grid-template-columns:auto 1fr; gap:12px 32px; background:var(--card); padding:20px; border-radius:16px; margin:0; max-width:640px; }
dt { color:var(--mut); } dd { margin:0; } .okc { color:var(--ok); } .koc { color:var(--ko); }
details { margin-top:20px; } summary { color:var(--mut); cursor:pointer; padding:8px 0; } details form { margin-top:8px; }
@media (max-width:640px) { nav { width:100%; } nav button { flex:1 1 auto; padding:10px 4px; font-size:15px; } .me { width:100%; justify-content:space-between; } }
.scroll { overflow-x:auto; background:var(--card); border-radius:16px; margin-bottom:14px; }
table { border-collapse:collapse; width:100%; font-size:14px; }
th, td { text-align:left; padding:11px 16px; border-bottom:1px solid var(--line); white-space:nowrap; }
th { color:var(--mut); font-weight:500; } tbody tr:last-child td { border-bottom:0; }
td.warn { color:var(--ko); }
`;

export const UI_JS = `
(function () {
  'use strict';
  var $ = function (id) { return document.getElementById(id); };
  var access = null, refresh = null, me = null, refreshing = null, timer = null;
  var tab = 'devices', drawn = {}, names = {}, oldest = null;

  function el(tag, text, cls) { var e = document.createElement(tag); if (text !== undefined && text !== null) e.textContent = String(text); if (cls) e.className = cls; return e; }

  async function raw(method, path, body, token) {
    var h = { 'accept': 'application/json' };
    if (token) h['authorization'] = 'Bearer ' + token;
    var opt = { method: method, headers: h, cache: 'no-store', credentials: 'omit' };
    if (body !== undefined) { h['content-type'] = 'application/json'; opt.body = JSON.stringify(body); }
    var r = await fetch(path, opt);
    var data = null;
    try { data = await r.json(); } catch (e) { data = null; }
    if (!r.ok) { var err = new Error(((data && data.error) || ('Erreur ' + r.status)) + (data && data.details ? ' : ' + data.details.join(', ') : '')); err.status = r.status; throw err; }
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
    c.textContent = ok ? 'Serveur en ligne' : 'Serveur injoignable';
    c.className = 'chip ' + (ok ? 'ok' : 'ko');
  }
  async function checkHealth() {
    try { var h = await raw('GET', '/api/health'); setHealth(h && h.status === 'ok'); }
    catch (e) { setHealth(false); }
  }

  function fmtUptime(s) { if (s < 90) return s + ' s'; if (s < 5400) return Math.round(s / 60) + ' min'; if (s < 172800) return Math.round(s / 3600) + ' h'; return Math.round(s / 86400) + ' j'; }

  function button(text, cls, fn) {
    var b = el('button', text, cls); b.type = 'button';
    b.onclick = async function () { b.disabled = true; try { await act(fn); } finally { b.disabled = false; } };
    return b;
  }
  /** Lance une action, affiche l'erreur eventuelle, puis recharge l'onglet. */
  async function act(fn) {
    try { await fn(); $('panelError').textContent = ''; await load(); }
    catch (e) { $('panelError').textContent = e.message; }
  }
  /** Ne redessine que si les donnees ont change : sinon le focus clavier serait perdu toutes les 5 s. */
  function changed(key, data) { var j = JSON.stringify(data); if (drawn[key] === j) return false; drawn[key] = j; return true; }
  function result(box, code, text, long) {
    box.textContent = '';
    var r = el('div', null, 'result');
    r.appendChild(el('span', code, 'code' + (long ? ' long' : ''))); r.appendChild(el('span', text, 'hint'));
    box.appendChild(r);
  }
  var path = encodeURIComponent;

  // ---- serveur ----
  var applying = false;
  async function loadServer() {
    var admin = me.role === 'admin', u = await api('GET', '/api/updates');
    if (changed('updates', u)) drawUpdates(u, admin);
    if (!admin) return;
    var s = await api('GET', '/api/status');
    if (!changed('server', s)) return;
    var dl = $('server'); dl.textContent = '';
    function row(k, v, cls) { dl.appendChild(el('dt', k)); dl.appendChild(el('dd', v, cls)); }
    row('Version', s.version);
    row('Démarré depuis', fmtUptime(s.uptimeSec));
    row('Navidrome', s.navidrome ? 'Joignable' : 'Injoignable : vérifiez NAVIDROME_URL, l\\'utilisateur et le mot de passe', s.navidrome ? 'okc' : 'koc');
    row('Téléphones connectés', s.connectedDevices);
    row('Controllers connectés', s.connectedControllers);
    row('Relais audio', s.relayEnabled ? 'Activé' : 'Désactivé');
  }

  function drawUpdates(u, admin) {
    var a = u.apply, st = a && a.state, busy = st === 'requested' || st === 'running', t = $('upText');
    // La page est servie par l'ancienne version : la recharger apres la mise a jour.
    if (applying && st === 'ok') { applying = false; alert('Mise à jour terminée. La page va se recharger.'); location.reload(); return; }
    t.className = u.updateAvailable ? '' : 'hint';
    t.textContent = !u.enabled ? 'Version ' + u.version + '. La recherche de mises à jour est désactivée.'
      : busy ? 'Mise à jour en cours. Le serveur redémarre, cela peut prendre quelques minutes.'
      : u.updateAvailable ? 'La version ' + u.latest + ' est disponible. Ce serveur utilise la ' + u.version + '.'
      : u.latest ? 'Ce serveur est à jour (version ' + u.version + ').' : 'Version ' + u.version + '.';
    if (st === 'failed' && u.updateAvailable) { t.textContent += ' La dernière tentative a échoué et la version actuelle est restée en place. Détails : /var/log/nial-control-update.log'; applying = false; }
    $('upCheck').hidden = !u.enabled || busy;
    $('upApply').hidden = !admin || !a || !u.updateAvailable || busy;
    $('upManual').hidden = !admin || !u.updateAvailable || busy;
    $('alertBox').hidden = !admin || !u.enabled;
    if (!admin) return;
    $('upCmd').textContent = u.command;
    $('upEnable').hidden = !!a;
    $('upEnableCmd').textContent = u.command.replace('update.sh', 'enable-web-update.sh');
    $('alertText').textContent = u.alerts === 'active' ? 'Un message part à ' + u.email + ' quand une nouvelle version est disponible.'
      : u.alerts === 'pending' ? 'Un lien de confirmation a été envoyé à ' + u.email + '. Ouvrez-le dans les 24 heures pour activer les alertes.'
      : 'Recevez un message quand une nouvelle version est disponible.';
    $('alertForm').hidden = u.alerts === 'active';
    $('alertOff').hidden = u.alerts === 'off';
    if (!$('alertEmail').value) $('alertEmail').value = u.email || u.suggestedEmail || '';
  }
  $('upCheck').addEventListener('click', function () {
    act(async function () {
      var r = await api('POST', '/api/updates/check');
      drawn.updates = null; loadNotice();
      if (r.adminNotified && me.role !== 'admin') alert('La version ' + r.latest + ' est disponible. L\\'administrateur est prévenu par e-mail.');
      else if (!r.updateAvailable) alert('Ce serveur est à jour.');
    });
  });
  $('upApply').addEventListener('click', function () {
    if (!confirm('Mettre à jour le serveur maintenant ? Il sera indisponible un court moment. Une sauvegarde est faite avant.')) return;
    act(async function () { await api('POST', '/api/updates/apply'); applying = true; });
  });
  $('alertForm').addEventListener('submit', function (ev) {
    ev.preventDefault();
    act(function () { return api('PUT', '/api/updates/alerts', { email: $('alertEmail').value.trim() }); });
  });
  $('alertOff').addEventListener('click', function () { act(function () { return api('DELETE', '/api/updates/alerts'); }); });

  // ---- serveur de licences : etat, maintenance, messages ----
  var shown = {}, noticeTimer = null;
  function duration(ms) { var h = Math.max(0, Math.round(ms / 3600000)); return h < 1 ? "moins d'une heure" : h + ' h'; }
  async function loadNotice() {
    if (!me) return;
    try {
      var n = await api('GET', '/api/notice'), l = n.link, c = $('link'), w = $('linkWarn');
      if (!me) return;
      c.hidden = false;
      c.textContent = l.state === 'connected' ? 'Serveur de licences connecté' : l.state === 'lost' ? 'Serveur de licences injoignable' : 'Serveur de licences : vérification…';
      c.className = 'chip ' + (l.state === 'connected' ? 'ok' : l.state === 'lost' ? 'ko' : '');
      w.hidden = l.state !== 'lost';
      w.className = 'warnbox' + (n.maintenance ? ' stop' : '');
      w.textContent = n.maintenance || 'Serveur de licences injoignable depuis ' + duration(Date.now() - l.lastContactAt) + '. Sans retour de la liaison, le service passera en maintenance dans ' + duration(l.maintenanceAt - Date.now()) + '.';
      if (n.notice && !shown[n.notice.id] && !$('popup').open) {
        shown[n.notice.id] = true;
        $('popupTitle').textContent = n.notice.title; $('popupText').textContent = n.notice.message;
        $('popup').showModal();
      }
    } catch (e) { /* la sante du serveur est deja affichee */ }
  }
  $('popupClose').addEventListener('click', function () { $('popup').close(); });

  // ---- telephones ----
  function batteryText(b) { return 'Batterie ' + Math.round(b.level * 100) + ' %' + (b.charging ? ', en charge' : ''); }
  var NET = { wifi: 'Wi-Fi', cellular: 'Données mobiles', ethernet: 'Ethernet', none: 'Sans réseau', other: 'Autre réseau' };

  async function loadDevices() {
    var list = (await api('GET', '/api/devices')).devices;
    // La position de lecture change sans cesse et n'est pas affichee ici : on l'ignore pour la comparaison.
    if (!changed('devices', JSON.parse(JSON.stringify(list, function (k, v) { return k === 'positionMs' || k === 'lastSeenAt' ? undefined : v; })))) return;
    var box = $('devices'); box.textContent = '';
    if (!list.length) { box.appendChild(el('p', 'Aucun téléphone. Créez un code ci-dessus, puis saisissez-le dans l\\'application NIAL Client.', 'hint')); return; }
    list.forEach(function (d) {
      var card = el('div', null, 'card'), top = el('div', null, 'top'), pending = d.status === 'pending';
      top.appendChild(el('span', d.name, 'name'));
      top.appendChild(el('span', pending ? 'À valider' : (d.online ? 'En ligne' : 'Hors ligne'), 'chip ' + (pending ? 'wait' : d.online ? 'ok' : '')));
      card.appendChild(top);
      var st = d.state || {}, pb = st.playback || {}, parts = [];
      if (!pending) card.appendChild(el('div', pb.title ? pb.title + (pb.artist ? ' · ' + pb.artist : '') : 'Aucune lecture', 'now' + (d.online && pb.status === 'playing' ? ' on' : '')));
      if (st.battery) parts.push(batteryText(st.battery));
      if (st.output) parts.push(st.output.name);
      if (st.network) parts.push(NET[st.network.type] || st.network.type);
      if (d.os) parts.push(d.os);
      if (st.appVersion) parts.push('Client ' + st.appVersion);
      if (parts.length) card.appendChild(el('div', parts.join(' · '), 'meta'));
      var acts = el('div', null, 'acts');
      if (pending) acts.appendChild(button('Valider', '', function () { return api('POST', '/api/devices/' + path(d.id) + '/approve', {}); }));
      else acts.appendChild(button('Renommer', 'sec', async function () {
        var n = prompt('Nouveau nom du téléphone', d.name);
        if (n && n.trim() && n.trim() !== d.name) await api('PATCH', '/api/devices/' + path(d.id), { name: n.trim() });
      }));
      acts.appendChild(button('Révoquer', 'danger', async function () {
        if (confirm('Révoquer « ' + d.name + ' » ? Il sera déconnecté immédiatement et ses données NIAL effacées.')) await api('POST', '/api/devices/' + path(d.id) + '/revoke');
      }));
      card.appendChild(acts);
      box.appendChild(card);
    });
  }

  // ---- comptes ----
  async function loadUsers() {
    var list = (await api('GET', '/api/users')).users;
    if (!changed('users', list)) return;
    var box = $('users'); box.textContent = '';
    list.forEach(function (u) {
      var self = u.id === me.id, url = '/api/users/' + path(u.id), admin = u.role === 'admin';
      var card = el('div', null, 'card'), who = el('div');
      who.appendChild(el('div', u.username + (self ? ' (vous)' : ''), 'name'));
      who.appendChild(el('div', (admin ? 'Administrateur' : 'Utilisateur') + (u.disabled ? ' · Désactivé' : ''), 'meta'));
      card.appendChild(who);
      if (!self) {
        var acts = el('div', null, 'acts');
        acts.appendChild(button(admin ? 'Retirer les droits admin' : 'Rendre administrateur', 'sec', async function () {
          if (admin || confirm('Donner à « ' + u.username + ' » tous les droits sur le serveur ?')) await api('PATCH', url, { role: admin ? 'user' : 'admin' });
        }));
        acts.appendChild(button('Réinitialiser le mot de passe', 'sec', async function () {
          var r = await api('POST', url + '/reset-token');
          result($('userResult'), r.token, 'Jeton pour ' + u.username + ', valable 30 minutes et affiché une seule fois. À saisir sur la page de connexion, dans « Mot de passe oublié ».', true);
        }));
        acts.appendChild(button(u.disabled ? 'Réactiver' : 'Désactiver', 'sec', function () { return api('PATCH', url, { disabled: !u.disabled }); }));
        acts.appendChild(button('Supprimer', 'danger', async function () {
          if (confirm('Supprimer définitivement le compte « ' + u.username + ' » et les téléphones qui lui appartiennent ?')) await api('DELETE', url);
        }));
        card.appendChild(acts);
      }
      box.appendChild(card);
    });
  }

  // ---- journal ----
  var EVENTS = {
    'auth.login': 'Connexion', 'auth.login_failed': 'Échec de connexion', 'auth.login_locked': 'Compte verrouillé', 'auth.logout': 'Déconnexion',
    'auth.refresh_reuse_detected': 'Jeton réutilisé (session coupée)', 'auth.session_revoked': 'Session révoquée', 'auth.password_changed': 'Mot de passe modifié', 'auth.password_reset': 'Mot de passe réinitialisé',
    'user.create': 'Compte créé', 'user.update': 'Compte modifié', 'user.delete': 'Compte supprimé', 'user.reset_token_issued': 'Jeton de réinitialisation créé',
    'pairing.code_created': 'Code d\\'association créé', 'pairing.device_registered': 'Téléphone associé', 'device.approve': 'Téléphone validé', 'device.update': 'Téléphone modifié', 'device.revoke': 'Téléphone révoqué',
    'device.connect': 'Téléphone connecté', 'device.disconnect': 'Téléphone déconnecté', 'device.auth_failed': 'Téléphone refusé', 'user.create_admin_cli': 'Administrateur créé (ligne de commande)', 'user.reset_token_cli': 'Jeton de réinitialisation créé (ligne de commande)',
    'update.alerts_on': 'Alertes de mise à jour activées', 'update.alerts_off': 'Alertes de mise à jour arrêtées', 'update.requested': 'Mise à jour lancée',
    'license.maintenance_on': 'Mise en maintenance (serveur de licences injoignable)', 'license.maintenance_off': 'Fin de la maintenance',
    'device.grant': 'Accès accordé', 'device.grant_removed': 'Accès retiré', 'relay.transfer': 'Transfert audio'
  };
  var WARN = /failed|locked|reuse/;

  async function loadAudit(more) {
    if (!more) {
      var r = await Promise.all([api('GET', '/api/users'), api('GET', '/api/devices')]);
      names = {};
      r[0].users.forEach(function (u) { names[u.id] = u.username; });
      r[1].devices.forEach(function (d) { names[d.id] = d.name; });
    }
    var list = (await api('GET', '/api/audit?limit=50' + (more && oldest ? '&before=' + oldest : ''))).events;
    var body = $('audit'); if (!more) body.textContent = '';
    function label(id) { return id ? names[id] || id.slice(0, 8) : '—'; }
    list.forEach(function (e) {
      var tr = el('tr');
      tr.appendChild(el('td', new Date(e.ts).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'medium' })));
      tr.appendChild(el('td', EVENTS[e.action] || e.action, WARN.test(e.action) ? 'warn' : ''));
      tr.appendChild(el('td', e.actorType === 'system' ? 'Serveur' : label(e.actorId)));
      tr.appendChild(el('td', label(e.target)));
      tr.appendChild(el('td', e.ip || '—'));
      body.appendChild(tr);
    });
    if (list.length) oldest = list[list.length - 1].id;
    $('auditMore').hidden = list.length < 50;
  }

  // ---- navigation ----
  var LOAD = { devices: loadDevices, users: loadUsers, audit: loadAudit, server: loadServer };
  function load() { return LOAD[tab](); }
  async function refreshTab() {
    try { await load(); $('panelError').textContent = ''; }
    catch (e) { if (e.status === 401) { signOut('Session expirée, reconnectez-vous.'); } else { $('panelError').textContent = e.message; } }
  }
  function open(name) {
    tab = name;
    Object.keys(LOAD).forEach(function (k) { $('tab-' + k).hidden = k !== name; });
    document.querySelectorAll('#tabs button').forEach(function (b) { if (b.dataset.tab === name) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current'); });
    $('panelError').textContent = '';
    refreshTab();
  }
  document.querySelectorAll('#tabs button').forEach(function (b) { b.addEventListener('click', function () { open(b.dataset.tab); }); });

  function show(loggedIn) {
    $('login').hidden = loggedIn; $('panel').hidden = !loggedIn;
    if (timer) { clearInterval(timer); timer = null; }
    if (noticeTimer) { clearInterval(noticeTimer); noticeTimer = null; }
    if (!loggedIn) return;
    document.querySelectorAll('#tabs .admin').forEach(function (b) { b.hidden = me.role !== 'admin'; });
    open('devices');
    loadNotice(); noticeTimer = setInterval(function () { if (!document.hidden) loadNotice(); }, 30000);
    // Le journal n'est pas recharge tout seul : cela effacerait les lignes plus anciennes deja affichees.
    timer = setInterval(function () { if (!document.hidden && tab !== 'audit') refreshTab(); }, 5000);
  }

  function signOut(message) {
    access = null; refresh = null; me = null; drawn = {}; names = {}; oldest = null; applying = false; $('alertEmail').value = ''; $('link').hidden = true; $('linkWarn').hidden = true; if ($('popup').open) $('popup').close();
    ['devices', 'users', 'audit', 'server', 'pairResult', 'userResult'].forEach(function (id) { $(id).textContent = ''; });
    $('loginError').textContent = message || '';
    show(false);
  }

  $('loginForm').addEventListener('submit', async function (ev) {
    ev.preventDefault(); $('loginError').textContent = '';
    try {
      var r = await raw('POST', '/api/auth/login', { identifier: $('user').value.trim(), password: $('pass').value });
      access = r.accessToken; refresh = r.refreshToken; me = r.user;
      $('pass').value = '';
      $('who').textContent = me.username;
      show(true);
    } catch (e) { $('loginError').textContent = e.message; }
  });

  $('resetForm').addEventListener('submit', async function (ev) {
    ev.preventDefault();
    var out = $('resetResult');
    try {
      await raw('POST', '/api/auth/reset', { token: $('resetToken').value.trim(), newPassword: $('resetPass').value });
      $('resetForm').reset(); out.className = 'okc'; out.textContent = 'Mot de passe changé. Vous pouvez vous connecter.';
    } catch (e) { out.className = 'koc'; out.textContent = e.message; }
  });

  $('logout').addEventListener('click', async function () {
    try { await api('POST', '/api/auth/logout'); } catch (e) { /* deja expiree */ }
    signOut();
  });

  $('pairForm').addEventListener('submit', function (ev) {
    ev.preventDefault();
    act(async function () {
      var r = await api('POST', '/api/pairing/codes', { name: $('pairName').value.trim() });
      result($('pairResult'), r.code, 'À saisir dans l\\'application NIAL Client. Valable 10 minutes, une seule fois. Validez ensuite le téléphone ici.');
      $('pairName').value = '';
    });
  });

  $('userForm').addEventListener('submit', function (ev) {
    ev.preventDefault();
    act(async function () {
      await api('POST', '/api/users', { username: $('newUser').value.trim(), password: $('newPass').value, role: $('newRole').value });
      $('userForm').reset(); $('userResult').textContent = '';
    });
  });

  $('auditMore').addEventListener('click', function () { loadAudit(true).catch(function (e) { $('panelError').textContent = e.message; }); });

  checkHealth(); setInterval(checkHealth, 10000);
  show(false);
})();
`;
