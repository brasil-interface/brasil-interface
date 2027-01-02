// Helpers of the tests that fake `fetch`: nothing here reaches a live API.
import { readFileSync } from "node:fs";
import { vi } from "vitest";
import type { BrasilInterfaceApiError } from "../src/errors.js";
import { repoRoot } from "./replay.js";

/** The message of every error: the function and then some text (C-ERR-3), as in the conformance test. */
export const MESSAGE = /^[a-zA-Z]+\.[a-zA-Z]+: ./u;
/** Values that are not a record. */
export const NOT_RECORDS: readonly unknown[] = [null, undefined, 5, true, "text", []];

interface Exchange {
  readonly request: { readonly method: string; readonly url: string };
  readonly response: { readonly body: unknown };
}

/** The first recorded request of a spec fixture, and the body of its reply. */
export function recording(
  domain: string,
  fixture: string,
): { method: string; url: string; body: unknown } {
  const file = new URL(`spec/domains/${domain}/fixtures/${fixture}.json`, repoRoot());
  const [exchange] = JSON.parse(readFileSync(file, "utf8")) as [Exchange];
  return { ...exchange.request, body: exchange.response.body };
}

/** Answers every request with one reply, and gives the function that lists the URLs asked for. */
export function answer(body: string, status = 200): () => string[] {
  const spy = vi
    .spyOn(globalThis, "fetch")
    .mockReset()
    .mockImplementation(async () => new Response(body, { status }));
  return () => spy.mock.calls.map(([url]) => String(url));
}

/** What a call raises, or what it returns when it does not raise. */
export async function outcome(call: () => Promise<unknown>): Promise<unknown> {
  try {
    return { returned: await call() };
  } catch (error) {
    return error;
  }
}

/** What a refused call names, and how many requests it sent: the kind, the field, the rule and a count. */
export async function refusal(call: () => Promise<unknown>): Promise<unknown[]> {
  const urls = answer("[]");
  const error = (await outcome(call)) as Partial<BrasilInterfaceApiError>;
  if (!MESSAGE.test(error.message ?? "")) {
    throw new Error(`no function or text in the message: ${error.message}`);
  }
  return [error.kind, error.field, error.rule, urls().length];
}
