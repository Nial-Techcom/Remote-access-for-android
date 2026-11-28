import { loadConfig } from './config.js';
import { buildApp, VERSION } from './app.js';

// NC-006 : fichiers crees en 0600 / dossiers en 0700 meme si le service n'est pas lance par systemd (UMask=0077).
process.umask(0o077);

const config = loadConfig();
const ctx = await buildApp(config);
await ctx.app.listen({ host: config.host, port: config.port });
ctx.app.log.info({ version: VERSION, relay: config.relayEnabled }, 'NIAL CONTROL demarre');

const shutdown = async (signal: string) => {
  ctx.app.log.info({ signal }, 'arret en cours');
  await ctx.app.close();
  ctx.db.close();
  process.exit(0);
};
process.on('SIGTERM', () => void shutdown('SIGTERM'));
process.on('SIGINT', () => void shutdown('SIGINT'));
