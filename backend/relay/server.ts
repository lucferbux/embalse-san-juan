/**
 * Fetches SAIH Tajo from Google Cloud's Madrid region, because SAIH drops connections from outside
 * Spain and Portugal, GitHub's runners included. See docs/decisions/0005-saih-relay-in-madrid.md.
 *
 * It reaches SAIH and nothing else. Cloud Run checks the caller before a request gets here.
 * No dependencies: Node runs this file as it is.
 */
import { createServer, type Server } from "node:http";

const SAIH_ORIGIN = "https://saihtajo.chtajo.es";
const TIMEOUT_MS = 25_000;

/** The SAIH URL for a request, or null when it isn't one of the two pages the backend reads. */
export function saihUrl(requestUrl: string): URL | null {
  if (!requestUrl.startsWith("/") || !URL.canParse(requestUrl, SAIH_ORIGIN)) return null;
  const url = new URL(requestUrl, SAIH_ORIGIN);
  if (url.origin !== SAIH_ORIGIN) return null;
  const isStationList = url.pathname === "/page-datos-tiempo-real" && url.search === "";
  const isData = url.pathname === "/index.php" && (url.searchParams.get("w") ?? "").startsWith("get-");
  return isStationList || isData ? url : null;
}

export function relayServer(fetchSaih: typeof fetch = fetch): Server {
  return createServer(async (request, response) => {
    const url = request.method === "GET" ? saihUrl(request.url ?? "") : null;
    if (!url) {
      response.writeHead(404).end();
      return;
    }
    try {
      const reply = await fetchSaih(url, {
        headers: { "User-Agent": request.headers["user-agent"] ?? "embalse-san-juan", Accept: "application/json" },
        redirect: "error",
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
      const body = Buffer.from(await reply.arrayBuffer());
      response.writeHead(reply.status, { "Content-Type": reply.headers.get("content-type") ?? "application/json" });
      response.end(body);
    } catch (error) {
      console.error(`SAIH unreachable: ${String(error)}`);
      response.writeHead(502).end();
    }
  });
}

if (import.meta.main) relayServer().listen(Number(process.env.PORT ?? 8080));
