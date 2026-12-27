// Scoreline push server: a Cloudflare Worker with a one-minute cron.
// The app registers its device token, subscriptions and Live Activity push tokens (POST /register, /activity).
// Every minute the Worker reads the ESPN scoreboards of the followed leagues and sends APNs pushes:
// Live Activity updates / ends, and alerts (kick-off, goals, half-time, final).

import { loadGames } from "./sources.js";


export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === "GET") return new Response("scoreline push ok\n");
    if (request.method !== "POST") return new Response("method not allowed", { status: 405 });
    let body;
    try { body = await request.json(); } catch { return new Response("bad json", { status: 400 }); }
    try {
      if (url.pathname === "/register") return await register(env, body);
      if (url.pathname === "/activity") return await activity(env, body);
    } catch (e) {
      return new Response("error: " + e.message, { status: 500 });
    }
    return new Response("not found", { status: 404 });
  },

  // The cron runs once a minute; each run checks three times, 20 seconds apart.
  // The 50-subrequest limit of the free plan is shared, so the later checks get a smaller share.
  async scheduled(_event, env, ctx) {
    ctx.waitUntil((async () => {
      // The free plan also allows only 50 database queries per run: what the checks need is read once.
      const known = { subs: null, sigs: null };
      for (let i = 0; i < 3; i++) {
        if (i > 0) await new Promise((r) => setTimeout(r, 20000));
        try { await tick(env, i === 0 ? 20 : 12, i === 0, known); } catch (e) { console.log("tick failed", e.message); }
      }
    })());
  },
};

const hex = (s) => typeof s === "string" && /^[0-9a-fA-F]{32,400}$/.test(s);
const envName = (s) => (s === "sandbox" ? "sandbox" : "production");

async function register(env, b) {
  if (!hex(b.token)) return new Response("bad token", { status: 400 });
  const now = Math.floor(Date.now() / 1000);
  const subs = Array.isArray(b.subs) ? b.subs.slice(0, 200) : [];
  const stmts = [
    env.DB.prepare("INSERT INTO devices (token, env, updated) VALUES (?1, ?2, ?3) ON CONFLICT(token) DO UPDATE SET env = ?2, updated = ?3")
      .bind(b.token, envName(b.env), now),
    env.DB.prepare("DELETE FROM subs WHERE token = ?1").bind(b.token),
  ];
  // Several rows per statement (at most 100 values each), to stay under the query limit.
  const valid = subs.filter((s) => s && s.espn && s.leagueId && s.entityId);
  for (let i = 0; i < valid.length; i += 14) {
    const part = valid.slice(i, i + 14);
    const values = part.flatMap((s) => [
      b.token, String(s.kind), String(s.leagueId), String(s.entityId), String(s.name || ""), String(s.espn), JSON.stringify(s.prefs || {}),
    ]);
    stmts.push(
      env.DB.prepare(`INSERT OR REPLACE INTO subs (token, kind, league, entity, name, espn, prefs) VALUES ${part.map(() => "(?,?,?,?,?,?,?)").join(",")}`)
        .bind(...values)
    );
  }
  await env.DB.batch(stmts);
  return new Response("ok");
}

async function activity(env, b) {
  if (!hex(b.pushToken) || !b.gameId || !b.espn) return new Response("bad request", { status: 400 });
  const now = Math.floor(Date.now() / 1000);
  await env.DB.prepare("INSERT OR REPLACE INTO activities (push_token, game_id, league, espn, env, created) VALUES (?1,?2,?3,?4,?5,?6)")
    .bind(b.pushToken, String(b.gameId), String(b.leagueId || ""), String(b.espn), envName(b.env), now).run();
  return new Response("ok");
}

// ---------- Cron ----------

async function tick(env, limit, cleanup, known) {
  const budget = { left: limit };
  const now = Math.floor(Date.now() / 1000);
  if (!known.subs) {
    known.subs = (await env.DB.prepare(
      "SELECT s.token, s.kind, s.league, s.entity, s.prefs, s.espn, d.env FROM subs s JOIN devices d ON d.token = s.token"
    ).all()).results;
  }
  if (!known.sigs) {
    known.sigs = new Map((await env.DB.prepare("SELECT id, sig FROM games").all()).results.map((r) => [r.id, r.sig]));
  }
  // Read every time: a Live Activity may have just started.
  const acts = (await env.DB.prepare("SELECT push_token, game_id, espn, env FROM activities WHERE created > ?1").bind(now - 12 * 3600).all()).results;
  const paths = [...new Set([...acts, ...known.subs].map((r) => r.espn))];
  // Each check starts with another league, so none is always last when the requests run out.
  const first = paths.length ? Math.floor(now / 20) % paths.length : 0;
  for (const path of [...paths.slice(first), ...paths.slice(0, first)]) {
    if (budget.left < 4) break;
    const subs = known.subs.filter((s) => s.espn === path), running = acts.filter((x) => x.espn === path);
    try { await handleLeague(env, path, budget, now, subs, running, known.sigs); } catch (e) { console.log("league failed", path, e.message); }
  }
  if (cleanup && new Date().getUTCMinutes() === 0) {
    await env.DB.prepare("DELETE FROM activities WHERE created < ?1").bind(now - 12 * 3600).run();
    await env.DB.prepare("DELETE FROM sent_alerts WHERE at < ?1").bind(now - 3 * 86400).run();
    await env.DB.prepare("DELETE FROM games WHERE updated < ?1").bind(now - 3 * 86400).run();
    await env.DB.prepare("DELETE FROM devices WHERE updated < ?1").bind(now - 60 * 86400).run();
    await env.DB.prepare("DELETE FROM subs WHERE token NOT IN (SELECT token FROM devices)").run();
  }
}

/** Half-time and the ends of periods: the statuses that have alerts of their own. */
function isBreak(status) {
  const s = String(status || "").toLowerCase();
  return s === "ht" || s.includes("half") || s.startsWith("end of");
}

async function handleLeague(env, path, budget, now, subs, acts, sigs) {
  const games = await loadGames(path, budget);
  for (const g of games) {
    const key = `${path}:${g.id}`;
    const sig = [g.state, g.home.score, g.away.score, g.status].join("|");
    const old = sigs.get(key);
    if (old === sig) continue;
    const gameActs = acts.filter((a) => a.game_id === g.id);
    // "match" subscriptions name the game itself; team subscriptions one of its sides.
    const gameSubs = subs.filter((s) => s.kind === "match" ? s.entity === g.id
      : s.entity === g.home.id || s.entity === g.away.id || s.kind === "competition");
    if (!gameActs.length && !gameSubs.length) continue; // nobody follows it
    // A source that lags (BBL's list still says "scheduled" after tip-off) must not drag a game backwards.
    // ("off" is a postponed or suspended game: it can be stopped at any time and resumed later.)
    const rank = { pre: 0, off: 0, in: 1, post: 2 };
    if (old && g.state !== "off" && (rank[old.split("|")[0]] ?? 0) > (rank[g.state] ?? 0)) continue;
    const needed = gameActs.length + (old ? gameSubs.length : 0);
    if (needed > budget.left) continue; // try again next minute
    const oldParts = old ? old.split("|") : null;
    // A goal or try ruled out: forget that its alert was sent, so the same score can be announced again.
    if (oldParts && (soccerLike(path) || path.startsWith("rugby")) &&
        (Number(g.home.score) < Number(oldParts[1]) || Number(g.away.score) < Number(oldParts[2]))) {
      await env.DB.prepare("DELETE FROM sent_alerts WHERE id = ?1").bind(`score-${g.id}-${oldParts[1]}-${oldParts[2]}`).run();
    }
    const scoreChanged = oldParts && (oldParts[1] !== g.home.score || oldParts[2] !== g.away.score);
    const stateChanged = !oldParts || oldParts[0] !== g.state;
    // Only the clock moved and no Live Activity shows it: nothing to send or save.
    if (oldParts && !scoreChanged && !stateChanged && !gameActs.length && !isBreak(g.status) && !isBreak(oldParts[3])) continue;
    await Promise.all(gameActs.map((a) => pushActivity(env, a, g, !!scoreChanged || stateChanged, budget)));
    if (oldParts) await Promise.all(alertsFor(path, g, oldParts, gameSubs).map((a) => pushAlert(env, a, budget)));
    await env.DB.prepare("INSERT INTO games (id, sig, updated) VALUES (?1,?2,?3) ON CONFLICT(id) DO UPDATE SET sig = ?2, updated = ?3").bind(key, sig, now).run();
    sigs.set(key, sig);
  }
}

// ---------- Alerts ----------

const LEAGUES = {
  nba: "NBA", mlb: "MLB", bbl: "easyCredit BBL", epl: "Premier League", bl1: "Bundesliga", bl2: "2. Bundesliga",
  bl3: "3. Liga", ucl: "Champions League", uel: "Europa League", uecl: "Conference League", seriea: "Serie A",
  laliga: "LALIGA", ligue1: "Ligue 1", champ: "Championship", dfb: "DFB-Pokal", fac: "FA Cup", wc: "World Cup",
  euro: "EURO", unl: "Nations League", friendly: "Friendlies", prem: "Premiership Rugby",
  euroleague: "EuroLeague", eurocup: "EuroCup", afcon: "Africa Cup", afconq: "AFCON Qualifying", copa: "Copa América", fibawc: "FIBA World Cup",
};

const logos = (...teams) => teams.map((t) => t.logo).filter(Boolean);

function soccerLike(path) { return path.startsWith("soccer/") || path.startsWith("openliga/"); }

export function alertsFor(path, g, old, subs) {
  const out = [];
  const [oldState, oldHome, oldAway, oldStatus] = old;
  // The NBA and MLB list the away side first, everyone else the home side.
  const left = path === "basketball/nba" || path === "baseball/mlb" ? g.away : g.home;
  const right = left === g.home ? g.away : g.home;
  const line = `${left.name} ${left.score}–${right.score} ${right.name}`;
  const perToken = new Map();
  for (const s of subs) {
    let p = {};
    try { p = JSON.parse(s.prefs) || {}; } catch {}
    const cur = perToken.get(s.token);
    // A team subscription wins over a competition subscription.
    if (!cur || (cur.s.kind === "competition" && s.kind !== "competition")) perToken.set(s.token, { s, p: { ...p } });
    // Both teams followed: whatever is on for either of them.
    else if (cur.s.kind !== "competition" && s.kind !== "competition") for (const k in p) cur.p[k] = cur.p[k] || p[k];
  }
  for (const { s, p } of perToken.values()) {
    const to = { token: s.token, env: s.env, url: `scoreline://game/${s.league}/${g.id}` };
    const league = LEAGUES[s.league] || "";
    const add = (title, body, id, pictures = logos(left, right)) => out.push({ ...to, title, body, id, logos: pictures });
    if (oldState === "pre" && g.state === "in" && p.start) add(`${left.name} vs ${right.name}`, ["Started", league].filter(Boolean).join(" · "), `start-${g.id}`);
    // Only a score that went up is news: one that goes down is a goal ruled out again.
    const homeUp = Number(g.home.score) > Number(oldHome), awayUp = Number(g.away.score) > Number(oldAway);
    if (oldState === "in" && g.state === "in" && p.scores && !path.startsWith("basketball") && !path.startsWith("bbl/") && !path.startsWith("euroleague/") && (homeUp || awayUp)) {
      const team = homeUp && awayUp ? `${left.name} & ${right.name}` : homeUp ? g.home.name : g.away.name;
      const emoji = soccerLike(path) ? "⚽ " : path.startsWith("rugby") ? "🏉 " : path.startsWith("baseball") ? "⚾ " : "";
      add(`${emoji}${team} score${homeUp && awayUp ? "" : "s"}${soccerLike(path) ? "!" : ""}`, `${line} · ${g.status}`, `score-${g.id}-${g.home.score}-${g.away.score}`,
        homeUp && awayUp ? logos(left, right) : logos(homeUp ? g.home : g.away));
    }
    if (g.state === "in" && p.periods && oldStatus !== g.status) {
      const st = g.status.toLowerCase();
      if (isBreak(st)) add(st === "ht" ? "Half-time" : g.status, line, `period-${g.id}-${g.status}`);
    }
    if (oldState !== "post" && g.state === "post" && p.final) {
      // No-spoiler mode: no score in the message.
      if (p.hideScores) { add(`${left.name} v ${right.name} is over`, league || "Finished", `final-${g.id}`); continue; }
      const l = Number(left.score), r = Number(right.score);
      const title = l === r ? "Full time" : l > r ? `${left.name} win ${l}–${r}` : `${right.name} win ${r}–${l}`;
      add(title, [line, league].filter(Boolean).join(" · "), `final-${g.id}`);
    }
  }
  return out;
}

// ---------- APNs ----------

let jwtCache = { token: "", at: 0 };

function b64url(buf) {
  const bytes = buf instanceof ArrayBuffer ? new Uint8Array(buf) : buf;
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

async function apnsJwt(env) {
  const now = Math.floor(Date.now() / 1000);
  if (jwtCache.token && now - jwtCache.at < 40 * 60) return jwtCache.token;
  const pem = env.APNS_KEY_P8.replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const header = b64url(new TextEncoder().encode(JSON.stringify({ alg: "ES256", kid: env.APNS_KEY_ID })));
  const claims = b64url(new TextEncoder().encode(JSON.stringify({ iss: env.APPLE_TEAM_ID, iat: now })));
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${header}.${claims}`));
  jwtCache = { token: `${header}.${claims}.${b64url(sig)}`, at: now };
  return jwtCache.token;
}

async function apns(env, { token, env: where, topic, type, priority, payload, collapse }, budget) {
  budget.left--;
  const host = where === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
  const headers = {
    authorization: `bearer ${await apnsJwt(env)}`,
    "apns-topic": topic,
    "apns-push-type": type,
    "apns-priority": String(priority),
    "content-type": "application/json",
  };
  if (collapse) headers["apns-collapse-id"] = collapse.slice(0, 64);
  const r = await fetch(`https://${host}/3/device/${token}`, { method: "POST", headers, body: JSON.stringify(payload) });
  if (r.ok) return { ok: true };
  let reason = "";
  try { reason = (await r.json()).reason || ""; } catch {}
  console.log("apns", r.status, reason, type);
  return { ok: false, status: r.status, reason };
}

async function pushActivity(env, a, g, important, budget) {
  const now = Math.floor(Date.now() / 1000);
  const done = g.state === "post" || g.state === "off";
  const aps = {
    timestamp: now,
    event: done ? "end" : "update",
    "content-state": {
      homeScore: String(g.home.score), awayScore: String(g.away.score),
      status: g.state === "post" ? "Final" : g.status, state: done ? "post" : g.state,
    },
    "stale-date": now + 600,
  };
  if (done) aps["dismissal-date"] = now + 15 * 60;
  const res = await apns(env, {
    token: a.push_token, env: a.env, topic: `${env.BUNDLE_ID}.push-type.liveactivity`, type: "liveactivity",
    priority: important ? 10 : 5, payload: { aps },
  }, budget);
  if (!res.ok && (res.status === 410 || res.reason === "BadDeviceToken" || res.reason === "Unregistered")) {
    await env.DB.prepare("DELETE FROM activities WHERE push_token = ?1").bind(a.push_token).run();
  }
}

async function pushAlert(env, a, budget) {
  // Every alert is sent once per device, however often a flaky source flips the game's state.
  const now = Math.floor(Date.now() / 1000);
  const ins = await env.DB.prepare("INSERT OR IGNORE INTO sent_alerts (token, id, at) VALUES (?1,?2,?3)").bind(a.token, a.id, now).run();
  if (ins.meta && ins.meta.changes === 0) return;
  const res = await apns(env, {
    token: a.token, env: a.env, topic: env.BUNDLE_ID, type: "alert", priority: 10, collapse: a.id,
    // "mutable-content" lets the app's notification extension add the team logos.
    payload: {
      aps: { alert: a.body ? { title: a.title, body: a.body } : { title: a.title }, sound: "default", "thread-id": "scores", "mutable-content": 1 },
      url: a.url, logos: a.logos,
    },
  }, budget);
  if (!res.ok && !(res.status === 410 || res.reason === "BadDeviceToken" || res.reason === "Unregistered")) {
    // A failed send may be retried next time.
    await env.DB.prepare("DELETE FROM sent_alerts WHERE token = ?1 AND id = ?2").bind(a.token, a.id).run();
  }
  if (!res.ok && (res.status === 410 || res.reason === "BadDeviceToken" || res.reason === "Unregistered")) {
    await env.DB.batch([
      env.DB.prepare("DELETE FROM subs WHERE token = ?1").bind(a.token),
      env.DB.prepare("DELETE FROM devices WHERE token = ?1").bind(a.token),
    ]);
  }
}
