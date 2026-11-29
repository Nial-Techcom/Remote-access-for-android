/** Parametres HTTP communs au serveur central et a la passerelle de flux. */

import { isIP } from 'node:net';

/** Par defaut seuls les proxys locaux sont de confiance (NC-001) : Caddy/Nginx/Zoraxy sur la meme machine, via loopback. */
export const trustedProxies: string[] = ['127.0.0.1/8', '::1/128'];

/**
 * Proxys supplementaires de confiance (variable TRUSTED_PROXIES), par exemple Zoraxy sur une autre machine du reseau local.
 * Un proxy de confiance peut dire quelle est l'adresse du client (X-Forwarded-For) : une liste trop large permettrait
 * a n'importe qui de falsifier son adresse et de contourner les limites de debit. On refuse donc les plages larges
 * (IPv4 plus large que /16, IPv6 plus large que /48), ce qui exclut notamment 0.0.0.0/0.
 */
export function parseTrustedProxies(raw: string): string[] {
  const out = [...trustedProxies];
  for (const item of raw.split(',').map((s) => s.trim()).filter(Boolean)) {
    const parts = item.split('/');
    const addr = parts[0] ?? '';
    const v = isIP(addr);
    if (!v || parts.length > 2) throw new Error(`Configuration invalide : TRUSTED_PROXIES contient une adresse incorrecte (${item})`);
    const max = v === 4 ? 32 : 128;
    const min = v === 4 ? 16 : 48;
    const prefix = parts[1] === undefined ? max : Number(parts[1]);
    if (!Number.isInteger(prefix) || prefix < min || prefix > max) throw new Error(`Configuration invalide : TRUSTED_PROXIES, plage trop large ou invalide (${item})`);
    out.push(`${addr}/${prefix}`);
  }
  return out;
}

/** Les liens de flux signes sont des jetons porteurs : ils ne doivent jamais apparaitre dans les journaux (NC-003). */
export const maskUrl = (url: string): string => url.replace(/^(\/s\/)[^/?#]+/, '$1[masque]');

export const logSerializers = {
  req(req: { method?: string; url?: string; host?: string; hostname?: string; ip?: string; socket?: { remotePort?: number } }) {
    return { method: req.method, url: maskUrl(req.url ?? ''), host: req.host ?? req.hostname, remoteAddress: req.ip, remotePort: req.socket?.remotePort };
  },
};
