// Invio Web Push: lo esegue l'Action .github/workflows/push.yml di aves-data a ogni commit "nuove notifiche".
// Confronta db/notifications.json prima/dopo il commit e manda le non lette nuove ai dispositivi in db/push_subscriptions.json.
// Uso: node push/notify.mjs <cartella checkout aves-data>   (env VAPID_PUBLIC, VAPID_PRIVATE)
// Sta qui e non nel repo dati: il PAT pubblico del sito scrive su aves-data e non deve poter cambiare codice che vede i secret.
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

// ponytail: created_at è ora locale senza fuso; finestra larga solo contro notifiche vecchie riscritte da una cache datata
const FRESH_MS = 12 * 3600e3;

/** Map user_id → [messaggi] delle notifiche non lette comparse con il commit. */
export function nuove(before, after, now = Date.now()) {
  const old = new Set(before.map((n) => n.id)), out = new Map();
  for (const n of after) {
    if (old.has(n.id) || n.is_read || !(now - Date.parse(n.created_at) < FRESH_MS)) continue;
    out.set(n.user_id, [...(out.get(n.user_id) || []), n.message]);
  }
  return out;
}

/** Endpoint scaduti: il servizio push risponde 404/410 (browser disinstallato, permesso revocato). */
export const scadute = (subs, results) =>
  new Set(subs.filter((_, i) => [404, 410].includes(results[i].reason?.statusCode)).map((s) => s.endpoint));

export const payload = (l) => ({ title: "AVES Tecnici", body: l.length === 1 ? l[0] : `Hai ${l.length} nuove notifiche:\n${l.join("\n")}` });

async function main(dir) {
  const show = (rev, f) => { try { return JSON.parse(execFileSync("git", ["-C", dir, "show", `${rev}:${f}`], { maxBuffer: 1 << 28 })); } catch { return []; } };
  // ponytail: HEAD~1 = commit precedente; ogni scrittura del sito (Contents API) è un push con un solo commit
  const subs = show("HEAD", "db/push_subscriptions.json");
  // Annuncio a mano (workflow_dispatch con testo, ANNUNCIO): va a tutti i dispositivi registrati.
  const out = process.env.ANNUNCIO ? new Map(subs.map((s) => [s.user_id, [process.env.ANNUNCIO]]))
    : nuove(show("HEAD~1", "db/notifications.json"), show("HEAD", "db/notifications.json"));
  const { default: wp } = await import("web-push");
  wp.setVapidDetails("https://rdagmr98.github.io/AVES/", process.env.VAPID_PUBLIC, process.env.VAPID_PRIVATE);
  const sent = subs.filter((s) => out.has(s.user_id));
  const r = await Promise.allSettled(sent.map((s) =>
    wp.sendNotification({ endpoint: s.endpoint, keys: s.keys }, JSON.stringify(payload(out.get(s.user_id))), { TTL: 86400, urgency: "high" })));
  // Le scadute escono dal file (stesso formato di GhDbService); il commit lo fa lo step successivo di push.yml.
  const dead = scadute(sent, r);
  if (dead.size) writeFileSync(`${dir}/db/push_subscriptions.json`, JSON.stringify(subs.filter((s) => !dead.has(s.endpoint))));
  // solo conteggi nel log: niente nomi né endpoint
  console.log(`destinatari ${out.size}, invii ${r.filter((x) => x.status === "fulfilled").length}/${r.length}, scadute rimosse ${dead.size}`);
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) await main(process.argv[2] || ".");
