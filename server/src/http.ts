/** Parametres HTTP communs au serveur central et a la passerelle de flux. */

/** Seuls les proxys locaux sont de confiance (NC-001) : Caddy/Nginx sur la meme machine ou le meme hote Proxmox via loopback. */
export const trustedProxies: string[] = ['127.0.0.1/8', '::1/128'];

/** Les liens de flux signes sont des jetons porteurs : ils ne doivent jamais apparaitre dans les journaux (NC-003). */
export const maskUrl = (url: string): string => url.replace(/^(\/s\/)[^/?#]+/, '$1[masque]');

export const logSerializers = {
  req(req: { method?: string; url?: string; host?: string; hostname?: string; ip?: string; socket?: { remotePort?: number } }) {
    return { method: req.method, url: maskUrl(req.url ?? ''), host: req.host ?? req.hostname, remoteAddress: req.ip, remotePort: req.socket?.remotePort };
  },
};
