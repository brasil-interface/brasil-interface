import { afterEach, expect, it, vi } from "vitest";
import { ibge } from "../src/index.js";

afterEach(() => {
  vi.unstubAllGlobals();
});

it("reads a reply with standard web functions only, for a runtime that has no Buffer", async () => {
  const text = JSON.stringify([
    { id: 35, sigla: "SP", nome: "São Paulo", regiao: { id: 3, sigla: "SE", nome: "Sudeste" } },
  ]);
  // One byte in each part, so a letter of two bytes is cut in half.
  const parts = [...new TextEncoder().encode(text)].map((byte) => new Uint8Array([byte]));
  // A reader made by hand: Node's own ReadableStream needs Buffer.
  const reader = {
    read() {
      return Promise.resolve({ done: parts.length === 0, value: parts.shift() });
    },
  };
  vi.stubGlobal("Buffer", undefined);
  vi.stubGlobal("fetch", async () => ({ status: 200, body: { getReader: () => reader } }));

  const states = await ibge.listStates({ baseUrl: "https://example.invalid" });

  expect(states.map((state) => state.name)).toEqual(["São Paulo"]);
});
