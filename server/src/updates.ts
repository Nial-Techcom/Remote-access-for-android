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

export const UPDATE_COMMAND = '/opt/nial-control/current/scripts/update.sh';
const SEMVER = /^\d{1,5}\.\d{1,5}\.\d{1,5}$/;
const isAlerts = (v: unknown): v is Alerts => v === 'off' || v === 'pending' || v === 'active';

export function isOlder(a: string, b: string): boolean {
  const x = a.replace(/-.*$/, '').split('.').map(Number), y = b.split('.').map(Number);
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return (x[i] ?? 0) < (y[i] ?? 0);
  return a.includes('-'); // 0.2.0-rc.1 precede 0.2.0
}

export interface UpdateOptions { version: string; serverUrl: string; dataDir: string; statusFile: string; fetchImpl?: typeof fetch }

export class UpdateService {
  private latest: string | null = null;
  private checkedAt: number | null = null;
  private saved: Saved | null = null;
  private readonly file: string;
  private readonly requestFile: string;

  constructor(private readonly o: UpdateOptions) {
    this.file = join(o.dataDir, 'updates.json');
    this.requestFile = join(o.dataDir, 'update-request');
    try {
      const s = JSON.parse(readFileSync(this.file, 'utf8')) as Partial<Saved>;
      if (typeof s.installationId === 'string' && typeof s.secret === 'string' && isAlerts(s.alerts)) this.saved = { installationId: s.installationId, secret: s.secret, email: s.email ?? null, alerts: s.alerts };
    } catch { /* premiere utilisation */ }
  }

  get enabled(): boolean { return this.o.serverUrl !== ''; }
  get email(): string | null { return this.saved?.email ?? null; }
  get alerts(): Alerts { return this.saved?.alerts ?? 'off'; }

  info(): UpdateInfo {
    return { version: this.o.version, latest: this.latest, updateAvailable: this.latest !== null && isOlder(this.o.version, this.latest), checkedAt: this.checkedAt, enabled: this.enabled };
  }

  /** requested : un utilisateur a demande la verification (l'administrateur peut alors recevoir un rappel). */
  async check(requested = false): Promise<UpdateInfo> {
    const s = this.saved?.email ? this.saved : null;
    const r = await this.call('check', { version: this.o.version, ...(s ? { ...this.ids(s), requested } : {}) });
    if (typeof r.latest !== 'string' || !SEMVER.test(r.latest)) throw new HttpError(502, 'Reponse inattendue du serveur de mises a jour');
    this.latest = r.latest; this.checkedAt = Date.now();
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

  private ids(s: Saved) { return { installationId: s.installationId, secret: s.secret }; }
  private save(s: Saved): void {
    writeFileSync(`${this.file}.tmp`, JSON.stringify(s), { mode: 0o600 });
    renameSync(`${this.file}.tmp`, this.file);
    this.saved = s;
  }

  private async call(action: string, body: object): Promise<Record<string, unknown>> {
    if (!this.enabled) throw new HttpError(409, 'La recherche de mises a jour est desactivee (UPDATE_SERVER_URL vide)');
    let res: Response;
    try {
      res = await (this.o.fetchImpl ?? fetch)(`${this.o.serverUrl}/api/v1/control/${action}`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body), redirect: 'error', signal: AbortSignal.timeout(20_000) });
    } catch (e) {
      const c = (e as { cause?: { code?: string }; name?: string });
      throw new HttpError(502, `Serveur de mises a jour injoignable depuis ce serveur (${c.cause?.code ?? c.name ?? 'erreur reseau'})`);
    }
    if (res.status === 429) throw new HttpError(429, 'Trop de demandes, reessayez plus tard');
    if (action === 'subscribe' && res.status === 503) throw new HttpError(502, "Aucun serveur mail n'est configure sur le serveur de licences (onglet E-mails)");
    if (action === 'subscribe' && (res.status === 424 || res.status === 502)) throw new HttpError(502, "Le serveur de licences n'a pas pu envoyer l'e-mail de confirmation : testez l'envoi dans son onglet E-mails");
    const data = res.ok ? await res.json().catch(() => null) as Record<string, unknown> | null : null;
    if (!data) throw new HttpError(502, `Le serveur de mises a jour a repondu une erreur (${res.status})`);
    return data;
  }
}
