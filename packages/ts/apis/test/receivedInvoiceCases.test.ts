import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import {
  type ArgumentCase,
  cases,
  company,
  expectedOf,
  type Fn,
  FUNCTIONS,
  optionsOf,
  replyOf,
  requestOf,
} from "./receivedInvoiceCases.js";
import { FakeServer, outcome } from "./receivedInvoiceServer.js";

const server = new FakeServer();

beforeAll(() => server.start());
afterAll(() => server.stop());
beforeEach(() => {
  server.seen = [];
});

describe("the shared arguments (R1 to R4)", () => {
  function call({ fn, request, options }: ArgumentCase): Promise<unknown> {
    return FUNCTIONS[fn](requestOf(fn, request), optionsOf(server.baseUrl, options));
  }

  beforeEach(() => {
    server.reply = replyOf({ text: "empty" });
  });

  it.each(cases.arguments.filter((each) => each.expect.error))("$id", async (each) => {
    expect(await outcome(() => call(each), each.expect.error)).toEqual(each.expect);
    expect(server.seen).toEqual([]);
  });

  it.each(cases.arguments.filter((each) => !each.expect.error))("$id", async (each) => {
    await call(each);
    const { body, ...wire } = cases.request;
    const sent = body.replace("{content}", String(each.expect.sends));
    expect(server.seen).toMatchObject([{ ...wire, client: company.name, body: sent }]);
  });
});

describe("the shared replies (R4 to R10)", () => {
  const calls = cases.replies.flatMap(({ expect: expected, ...each }) =>
    Object.entries(expected).map(([fn, wanted]) => ({ ...each, fn: fn as Fn, wanted })),
  );

  it.each(calls)("$id in $fn", async ({ request, reply, fn, wanted }) => {
    server.reply = replyOf(reply);
    const got = await outcome(
      () => FUNCTIONS[fn](requestOf(fn, request), optionsOf(server.baseUrl)),
      wanted.error,
    );
    expect(got).toEqual(expectedOf(wanted, reply));
    expect(server.seen).toHaveLength(1);
  });
});
