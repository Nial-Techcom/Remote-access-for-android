import type { Db } from './db.js';
import { nowMs } from './db.js';

export interface HousekeepingResult { sessions: number; pairingCodes: number; pendingDevices: number; commands: number; hashes: number }

const DAY = 24 * 3600_000;

/** Purge les donnees perimees pour borner la taille de la base (voir constat NC-004). Le journal d'audit est conserve. */
export function housekeeping(db: Db, now = nowMs()): HousekeepingResult {
  const n = (r: { changes: number | bigint }) => Number(r.changes);
  const sessions = n(db.prepare('DELETE FROM sessions WHERE abs_exp < ? OR refresh_exp < ? OR (revoked_at IS NOT NULL AND revoked_at < ?)').run(now, now, now - 7 * DAY));
  const pairingCodes = n(db.prepare('DELETE FROM pairing_codes WHERE expires_at < ?').run(now - 3600_000));
  // Appareil enregistre mais jamais valide : la demande d'association expire apres 24 h
  const pendingDevices = n(db.prepare("DELETE FROM devices WHERE status = 'pending' AND created_at < ?").run(now - DAY));
  db.prepare("UPDATE commands SET status = 'expired' WHERE status IN ('queued','sent') AND exp < ?").run(now);
  const commands = n(db.prepare("DELETE FROM commands WHERE status NOT IN ('queued','sent') AND created_at < ?").run(now - 30 * DAY));
  const hashes = n(db.prepare('DELETE FROM song_hashes WHERE updated_at < ?').run(now - 90 * DAY));
  return { sessions, pairingCodes, pendingDevices, commands, hashes };
}
