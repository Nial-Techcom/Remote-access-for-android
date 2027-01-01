import { randomBytes, randomUUID } from 'node:crypto';
import { existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { HttpError } from './auth.js';

/**
 * Recherche de mises a jour aupres du serveur NIAL (depot prive Nial-Infra-licence), qui connait la derniere version publiee et envoie
 * les e-mails. Donnees transmises : la version installee. L'adresse de l'administrateur et un identifiant aleatoire ne sont transmis
 * que s'il active les alertes. Ce service ne telecharge et n'execute rien : l'installation est faite par scripts/update.sh, en root.
 */
export type Alerts = 'off' | 'pending' | 'active';
export interface UpdateInfo { version: string; latest: string | null; updateAvailable: boolean; checkedAt: number | null; enabled: boolean }
export interface ApplyState { state: 'ready' | 'requested' | 'running' | 'ok' | 'failed'; ts: number }
interface Saved { installationId: string; secret: string; email: string | null; alerts: Alerts }

export interface Notice { id: string; level: 'info' | 'maintenance'; title: string; message: string }
/** maintenanceAt : moment ou le service sera mis en maintenance si la liaison ne revient pas. */
export interface LinkInfo { state: 'unknown' | 'connected' | 'lost'; lastContactAt: number; maintenanceAt: number; maintenance: boolean }

export const HEARTBEAT_MS = 5 * 60_000;
export const MAINTENANCE_AFTER_MS = 72 * 3600_000;
/** Echecs de suite exiges depuis le demarrage : une machine rallumee apres des jours d'arret a le temps de joindre le serveur. */
const MIN_FAILURES = 3;
export const UPDATE_COMMAND = '/opt/nial-control/current/scripts/update.sh';
const SEMVER = /^\d{1,5}\.\d{1,5}\.\d{1,5}$/;
const isAlerts = (v: unknown): v is Alerts => v === 'off' || v === 'pending' || v === 'active';

export function isOlder(a: string, b: string): boolean {
  const x = a.replace(/-.*$/, '').split('.').map(Number), y = b.split('.').map(Number);
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return (x[i] ?? 0) < (y[i] ?? 0);
  return a.includes('-'); // 0.2.0-rc.1 precede 0.2.0
}

export interface UpdateOptions { version: string; serverUrl: string; dataDir: string; statusFile: string; fetchImpl?: typeof fetch; now?: () => number }

export class UpdateService {
  private latest: string | null = null;
  private checkedAt: number | null = null;
  private saved: Saved | null = null;
  private readonly file: string;
  private readonly requestFile: string;
  private readonly linkFile: string;
  private readonly now: () => number;
  private lastContact: number;
  private failures = 0;
  private contacted = false;
  private current: Notice | null = null;

  constructor(private readonly o: UpdateOptions) {
    this.file = join(o.dataDir, 'updates.json');
    this.requestFile = join(o.dataDir, 'update-request');
    this.linkFile = join(o.dataDir, 'license-link.json');
    this.now = o.now ?? Date.now;
    // Premiere utilisation : les 72 h partent de maintenant.
    this.lastContact = this.now();
    try {
      const t = (JSON.parse(readFileSync(this.linkFile, 'utf8')) as { lastContactAt?: unknown }).lastContactAt;
      if (typeof t === 'number' && t > 0) this.lastContact = Math.min(t, this.now()); // horloge reculee
    } catch { this.writeLink(); }
    try {
      const s = JSON.parse(readFileSync(this.file, 'utf8')) as Partial<Saved>;
      if (typeof s.installationId === 'string' && typeof s.secret === 'string' && isAlerts(s.alerts)) this.saved = { installationId: s.installationId, secret: s.secret, email: s.email ?? null, alerts: s.alerts };
    } catch { /* premiere utilisation */ }
  }

  get enabled(): boolean { return this.o.serverUrl !== ''; }
  get email(): string | null { return this.saved?.email ?? null; }
  get alerts(): Alerts { return this.saved?.alerts ?? 'off'; }

  /** Message publie par le serveur de licences pour tous les serveurs. */
  get notice(): Notice | null { return this.current; }

  link(): LinkInfo {
    const maintenanceAt = this.lastContact + MAINTENANCE_AFTER_MS;
    return { state: this.failures > 0 ? 'lost' : this.contacted ? 'connected' : 'unknown', lastContactAt: this.lastContact, maintenanceAt, maintenance: this.failures >= MIN_FAILURES && this.now() >= maintenanceAt };
  }

  /** Contact regulier. Renvoie le delai avant le suivant : rapproche quand la liaison est perdue. */
  async beat(): Promise<number> {
    try { await this.check(); } catch { /* compte dans call() */ }
    return this.failures > 0 ? 60_000 : HEARTBEAT_MS;
  }

  info(): UpdateInfo {
    return { version: this.o.version, latest: this.latest, updateAvailable: this.latest !== null && isOlder(this.o.version, this.latest), checkedAt: this.checkedAt, enabled: this.enabled };
  }

  /** requested : un utilisateur a demande la verification (l'administrateur peut alors recevoir un rappel). */
  async check(requested = false): Promise<UpdateInfo> {
    const s = this.saved?.email ? this.saved : null;
    const r = await this.call('check', { version: this.o.version, ...(s ? { ...this.ids(s), requested } : {}) });
    if (typeof r.latest !== 'string' || !SEMVER.test(r.latest)) throw new HttpError(502, 'Reponse inattendue du serveur de mises a jour');
    this.latest = r.latest; this.checkedAt = this.now();
    // Desinscription depuis un e-mail, ou adresse jamais confirmee : le serveur de mises a jour fait foi.
    if (s && s === this.saved && isAlerts(r.alerts) && r.alerts !== s.alerts) this.save({ ...s, alerts: r.alerts, email: r.alerts === 'off' ? null : s.email });
    return this.info();
  }

  async subscribe(email: string): Promise<Alerts> {
    const s = this.saved ?? { installationId: randomUUID(), secret: randomBytes(32).toString('base64url'), email: null, alerts: 'off' as Alerts };
    const r = await this.call('subscribe', { ...this.ids(s), version: this.o.version, email });
    const alerts = r.alerts === 'active' ? 'active' : 'pending';
    this.save({ ...s, email, alerts });
    return alerts;
  }

  async unsubscribe(): Promise<void> {
    if (!this.saved) return;
    await this.call('unsubscribe', this.ids(this.saved));
    this.save({ ...this.saved, email: null, alerts: 'off' });
  }

  /** null : la mise a jour depuis la page web n'est pas activee (scripts/enable-web-update.sh). Le fichier d'etat appartient a root. */
  applyState(): ApplyState | null {
    try {
      const s = JSON.parse(readFileSync(this.o.statusFile, 'utf8')) as Partial<ApplyState>;
      if (!['ready', 'running', 'ok', 'failed'].includes(String(s.state))) return null;
      const ts = Number(s.ts) || 0;
      if (existsSync(this.requestFile)) return { state: 'requested', ts };
      // Machine arretee en pleine mise a jour : ne pas rester bloque sur « en cours » (l'unite s'arrete a 30 min).
      return { state: s.state === 'running' && Date.now() - ts > 45 * 60_000 ? 'failed' : s.state!, ts };
    } catch { return null; }
  }

  /** Depose une demande vide : l'unite systemd nial-update.path la detecte. Aucun parametre ne passe du service vers root. */
  requestApply(): void {
    const st = this.applyState();
    if (!st) throw new HttpError(409, `Mise a jour depuis cette page non activee. Sur le serveur, en root : ${UPDATE_COMMAND}`);
    if (st.state === 'requested' || st.state === 'running') throw new HttpError(409, 'Une mise a jour est deja en cours');
    if (!this.info().updateAvailable) throw new HttpError(409, 'Aucune mise a jour disponible');
    writeFileSync(this.requestFile, '', { mode: 0o600 });
  }

  private contact(body: Record<string, unknown>): void {
    this.failures = 0; this.contacted = true; this.lastContact = this.now();
    this.writeLink();
    if (!('notice' in body)) return;
    const n = body.notice as Partial<Notice> | null;
    const text = (v: unknown, max: number): v is string => typeof v === 'string' && v.length > 0 && v.length <= max;
    this.current = n && text(n.id, 64) && text(n.title, 80) && text(n.message, 1000) ? { id: n.id, title: n.title, message: n.message, level: n.level === 'maintenance' ? 'maintenance' : 'info' } : null;
  }
  private writeLink(): void {
    try { writeFileSync(this.linkFile, JSON.stringify({ lastContactAt: this.lastContact }), { mode: 0o600 }); } catch { /* disque plein : la valeur reste en memoire */ }
  }

  private ids(s: Saved) { return { installationId: s.installationId, secret: s.secret }; }
  private save(s: Saved): void {
    writeFileSync(`${this.file}.tmp`, JSON.stringify(s), { mode: 0o600 });
    renameSync(`${this.file}.tmp`, this.file);
    this.saved = s;
  }

  private async call(action: string, body: object): Promise<Record<string, unknown>> {
    if (!this.enabled) { this.failures++; throw new HttpError(409, 'La recherche de mises a jour est desactivee (UPDATE_SERVER_URL vide)'); }
    let res: Response;
    try {
      res = await (this.o.fetchImpl ?? fetch)(`${this.o.serverUrl}/api/v1/control/${action}`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body), redirect: 'error', signal: AbortSignal.timeout(20_000) });
    } catch (e) {
      this.failures++;
      const c = (e as { cause?: { code?: string }; name?: string });
      throw new HttpError(502, `Serveur de mises a jour injoignable depuis ce serveur (${c.cause?.code ?? c.name ?? 'erreur reseau'})`);
    }
    const reply = await res.json().catch(() => null) as Record<string, unknown> | null;
    // Seule une reponse du serveur lui-meme compte : une page d'erreur de Cloudflare ou d'un proxy n'est pas un contact.
    if (reply && typeof reply === 'object' && (res.ok || (typeof reply.error === 'string' && (res.status < 500 || res.status === 503)))) this.contact(reply);
    else this.failures++;
    if (res.status === 429) throw new HttpError(429, 'Trop de demandes, reessayez plus tard');
    if (action === 'subscribe' && res.status === 503) throw new HttpError(502, "Aucun serveur mail n'est configure sur le serveur de licences (onglet E-mails)");
    if (action === 'subscribe' && (res.status === 424 || res.status === 502)) throw new HttpError(502, "Le serveur de licences n'a pas pu envoyer l'e-mail de confirmation : testez l'envoi dans son onglet E-mails");
    const data = res.ok ? reply : null;
    if (!data) throw new HttpError(502, `Le serveur de mises a jour a repondu une erreur (${res.status})`);
    return data;
  }
}
