import type { AddressInfo } from "node:net";
import { afterEach, describe, expect, it } from "vitest";
import { relayServer, saihUrl } from "../relay/server.ts";
import { MAIN_STATION, SAIH_BASE, SAIH_DISCOVERY_PATH } from "../src/config.js";

describe("SAIH relay", () => {
  it("passes the paths the backend asks for unchanged", () => {
    for (const path of [MAIN_STATION.path, SAIH_DISCOVERY_PATH, "index.php?w=get-estacion-grafico-grande&x=a%2Fb"]) {
      expect(saihUrl(`/${path}`)?.href).toBe(new URL(path, SAIH_BASE).href);
    }
  });

  it("reaches nothing but SAIH's data", () => {
    for (const path of ["/", "//example.com/index.php?w=get-x", "http://example.com/", "/index.php?w=login", "/admin", "/\\example.com/index.php?w=get-x"]) {
      expect(saihUrl(path)).toBeNull();
    }
  });

  let server: ReturnType<typeof relayServer> | undefined;
  afterEach(() => server?.close());
  const start = async (fetchSaih: typeof fetch) => {
    server = relayServer(fetchSaih);
    await new Promise<void>((done) => server!.listen(0, "127.0.0.1", done));
    return `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  };

  it("returns SAIH's status and body, and never forwards the caller's token", async () => {
    let sent: Headers | undefined;
    const base = await start(async (_url, init) => {
      sent = new Headers(init?.headers);
      return new Response('{"response":1}', { status: 203 });
    });
    const reply = await fetch(`${base}/${MAIN_STATION.path}`, { headers: { Authorization: "Bearer x" } });
    expect([reply.status, await reply.text()]).toEqual([203, '{"response":1}']);
    expect(sent!.has("authorization")).toBe(false);
  });

  it("answers 502 when SAIH can't be reached", async () => {
    const base = await start(async () => Promise.reject(new Error("timeout")));
    expect((await fetch(`${base}/${MAIN_STATION.path}`)).status).toBe(502);
  });
});
