// Imports one entry of the built package, calls another client, then the login. Prints the modules that each step loaded.
// With "none", the runtime has no Node module and no Buffer. Run by load.test.ts, next to the built files.
import { registerHooks } from "node:module";
import { createServer } from "node:http";
import process from "node:process";

const [entry, runtime] = process.argv.slice(2);
const NODE_PART = /^node:|^\.\/secretRequest\.js$/u;
const loaded = [];
registerHooks({
  resolve(specifier, context, next) {
    if (context.parentURL === import.meta.url) {
      return next(specifier, context);
    }
    loaded.push(specifier);
    if (runtime === "none" && specifier.startsWith("node:")) {
      throw new Error(`no ${specifier}`);
    }
    return next(specifier, context);
  },
});
function step() {
  return loaded.splice(0).filter((name) => NODE_PART.test(name));
}

let requests = 0;
const server = createServer((_, reply) => {
  requests += 1;
  reply.end("[]");
});
await new Promise((resolve) => {
  server.listen(0, "127.0.0.1", resolve);
});
const baseUrl = `http://127.0.0.1:${server.address().port}`;

const library = await import(entry);
const imported = step();
const { ibge = library, bcbSgs = library, govbr } = library;
await (ibge.listStates?.({ baseUrl }) ??
  bcbSgs.getSeries(1, "2024-01-01", "2024-01-02", { baseUrl }));
const other = { loaded: step(), requests };

let login = null;
if (govbr !== undefined) {
  requests = 0;
  if (runtime === "none") {
    Reflect.deleteProperty(globalThis, "Buffer");
  }
  const same = { state: "s", expectedState: "s", expectedNonce: "n", codeVerifier: "v".repeat(43) };
  const error = await govbr
    .exchangeCode({
      clientId: "c",
      clientSecret: "x",
      redirectUri: "https://app.example/",
      code: "c",
      issuer: baseUrl,
      ...same,
    })
    .catch((caught) => caught);
  login = { loaded: step(), requests, kind: error.kind, message: error.message };
}
process.stdout.write(JSON.stringify({ imported, other, login }));
process.exit();
