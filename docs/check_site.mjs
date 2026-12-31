// Runs the site's own code: the sidebar lists every domain, in Spanish too, and the Run
// box of every core function has an example and opens with a result.
import { readFileSync } from 'node:fs';
import { createServer } from 'vite';
import config from './astro.config.mjs';

const { domains } = JSON.parse(readFileSync(new URL('./src/data/generated/catalog.json', import.meta.url), 'utf8'));
const server = await createServer({
  configFile: false,
  root: import.meta.dirname,
  logLevel: 'error',
  resolve: config.vite.resolve,
  server: { middlewareMode: true, ws: false, watch: null },
  appType: 'custom',
});
const { CATEGORY_GROUPS, DOMAIN_TITLE_ES } = await server.ssrLoadModule('/src/lib/catalog.ts');
const { executeOffline } = await server.ssrLoadModule('/src/lib/runner.ts');
const { getInitialInput, getPresets } = await server.ssrLoadModule('/src/lib/runner-presets.ts');

const wrong = [];
const listed = CATEGORY_GROUPS.flatMap((group) => group.domains.map((id) => `${id} (${group.package})`));
const known = domains.map((domain) => `${domain.id} (${domain.package})`);
for (const name of known) {
  const times = listed.filter((other) => other === name).length;
  if (times !== 1) wrong.push(`${name} is ${times} times in CATEGORY_GROUPS of src/lib/catalog.ts, not once`);
}
for (const { id } of domains) {
  if (!DOMAIN_TITLE_ES[id]) wrong.push(`${id} has no Spanish title in DOMAIN_TITLE_ES of src/lib/catalog.ts`);
}
for (const name of listed) {
  if (!known.includes(name)) wrong.push(`${name} is in CATEGORY_GROUPS of src/lib/catalog.ts, and there is no such domain`);
}
for (const fn of domains.filter((domain) => domain.package === 'core').flatMap((domain) => domain.functions)) {
  if (fn.kind !== 'generate' && fn.params.length > 0 && getPresets(fn.domain, fn.op).length === 0) {
    wrong.push(`${fn.id}: its Run box has no example in src/lib/presets`);
  }
  const result = await executeOffline(fn.domain, fn.op, getInitialInput(fn.domain, fn.op));
  if (!result.ok) wrong.push(`${fn.id}: its Run box opens with ${result.kind}: ${result.message}`);
}
await server.close();
console.log(wrong.join('\n') || 'ok: the sidebar lists every domain, and every Run box opens with a result');
process.exitCode = wrong.length > 0 ? 1 : 0;
