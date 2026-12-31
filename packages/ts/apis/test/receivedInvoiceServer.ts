import type { IncomingHttpHeaders } from "node:http";
import { createServer, type Server } from "node:https";
import type { AddressInfo } from "node:net";
import type { TLSSocket } from "node:tls";
import { inspect } from "node:util";
import type { BrasilInterfaceApiError } from "../src/errors.js";
import { type Issued, issue } from "./certificates.js";
import { TAX_ID } from "./receivedInvoiceSamples.js";

export const companyRoot = issue("Invented Company Root", "ca");
export const companyMiddle = issue("Invented Company CA", "ca", companyRoot);
export const company = issue("EMPRESA INVENTADA:12ABC34501DE35", "client", companyMiddle);
export const stranger = issue("OUTRA EMPRESA INVENTADA", "client", companyMiddle);
export const serverRoot = issue("Invented Server Root", "ca");
export const otherRoot = issue("Another Server Root", "ca");
export const certificatePem = company.certPem + companyMiddle.certPem;

interface Seen {
  readonly line: string;
  readonly headers: IncomingHttpHeaders;
  readonly body: string;
  readonly client: string | undefined;
}

interface Reply {
  status?: number;
  body?: string | Buffer;
  headers?: Record<string, string>;
  /** Never answers. */
  silent?: boolean;
}

/** An HTTPS server on 127.0.0.1 that takes only certificates of the invented company root. */
export class FakeServer {
  seen: Seen[] = [];
  reply: Reply = {};
  readonly #server: Server;

  constructor(issuer: Issued = serverRoot) {
    const own = issue("127.0.0.1", "server", issuer);
    this.#server = createServer(
      {
        key: own.keyPem,
        cert: own.certPem,
        ca: companyRoot.certPem,
        requestCert: true,
        rejectUnauthorized: true,
      },
      (req, res) => {
        const parts: Buffer[] = [];
        req.on("data", (part: Buffer) => parts.push(part));
        req.on("end", () => {
          const peer = (req.socket as TLSSocket).getPeerCertificate();
          this.seen.push({
            line: `${req.method} ${req.url}`,
            headers: req.headers,
            body: Buffer.concat(parts).toString(),
            client: peer.subject?.CN as string | undefined,
          });
          const { status = 200, body = "", headers = {}, silent = false } = this.reply;
          if (!silent) {
            res.writeHead(status, headers);
            res.end(body);
          }
        });
      },
    );
  }

  get baseUrl(): string {
    return `https://127.0.0.1:${(this.#server.address() as AddressInfo).port}/`;
  }

  async start(): Promise<void> {
    await new Promise<void>((resolve) => {
      this.#server.listen(0, "127.0.0.1", resolve);
    });
  }

  stop(): void {
    this.#server.closeAllConnections();
    this.#server.close();
  }
}

/** One line from the middle of a PEM, enough to know it by. */
function lineOf(pem: string): string {
  return pem.split("\n")[1] ?? "";
}

const SECRETS = [
  lineOf(company.keyPem),
  lineOf(stranger.keyPem),
  lineOf(company.certPem),
  TAX_ID,
  "server motive",
  "Empresa Inventada",
];

/** Kind, rule and field of the error, after a check that nothing secret is in it and it has no cause (R10). */
export async function failure(run: () => Promise<unknown>): Promise<unknown[]> {
  try {
    await run();
  } catch (error) {
    const shown = inspect(error, { depth: 9, showHidden: true }) + JSON.stringify(error);
    if (SECRETS.some((secret) => shown.includes(secret)) || (error as Error).cause !== undefined) {
      throw new Error("the error shows a secret or has a cause");
    }
    const { kind, rule, field } = error as BrasilInterfaceApiError;
    return [kind, rule, field];
  }
  throw new Error("no error was raised");
}
