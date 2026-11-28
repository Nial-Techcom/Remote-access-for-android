import { describe, expect, it } from 'vitest';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { openDb } from '../src/db.js';

/** NC-007 : la commande de sauvegarde ne doit jamais interpreter le chemin comme du SQL. */
describe('CLI : sauvegarde', () => {
  it('produit une copie valide meme avec un nom de fichier hostile', () => {
    const d = mkdtempSync(join(tmpdir(), 'nial-cli-'));
    openDb(d).close();
    const dest = join(d, "x'; DROP TABLE users;--.db");
    execFileSync(process.execPath, ['--no-warnings', '--import', 'tsx', 'src/cli.ts', 'backup', dest], { env: { ...process.env, DATA_DIR: d }, stdio: 'pipe' });
    expect(existsSync(dest)).toBe(true);
    const copy = new DatabaseSync(dest, { readOnly: true });
    expect((copy.prepare('PRAGMA integrity_check').get() as { integrity_check: string }).integrity_check).toBe('ok');
    expect((copy.prepare("SELECT COUNT(*) AS n FROM sqlite_master WHERE name = 'users'").get() as { n: number }).n).toBe(1);
    copy.close();
    // la base d'origine est intacte
    const orig = new DatabaseSync(join(d, 'nial.db'), { readOnly: true });
    expect((orig.prepare("SELECT COUNT(*) AS n FROM sqlite_master WHERE name = 'users'").get() as { n: number }).n).toBe(1);
    orig.close();
  });
});
