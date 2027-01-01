// Game sources. Every source returns the same shape:
// { id, date, state: "pre"|"in"|"post"|"off", status, home: {id, name, abbr, score}, away: {...} }
// The "path" says where a league comes from: "soccer/ger.1" (ESPN), "openliga/bl3" (OpenLigaDB), "bbl/bbl" (easycredit-bbl.de),
// "euroleague/E" (EuroLeague).

const ESPN = "https://site.api.espn.com/apis/site/v2/sports";
const DAY = 86400000;

export async function loadGames(path, budget) {
  if (path.startsWith("openliga/")) return openliga(path.split("/")[1], budget);
  if (path.startsWith("bbl/")) return bbl(budget);
  if (path.startsWith("euroleague/")) return euroleague(path.split("/")[1], budget);
  let events = await scoreboard(path, null, budget);
  if (new Date().getUTCHours() < 6 && budget.left > 10) {
    const y = new Date(Date.now() - DAY).toISOString().slice(0, 10).replaceAll("-", "");
    events = events.concat(await scoreboard(path, y, budget));
  }
  // ESPN's FIBA World Cup feed also carries the women's tournament (the men play in 2027, 2031 …).
  if (path === "basketball/fiba") events = events.filter((e) => (e.season?.year ?? 3) % 4 === 3);
  return events.map(parseEvent).filter(Boolean);
}

async function scoreboard(path, date, budget) {
  budget.left--;
  const q = date ? `?dates=${date}` : "";
  const r = await fetch(`${ESPN}/${path}/scoreboard${q}`, { cf: { cacheTtl: 5 } });
  if (!r.ok) return [];
  const d = await r.json();
  return d.events || [];
}

function parseEvent(e) {
  const comp = (e.competitions || [])[0] || {};
  const cs = comp.competitors || [];
  const side = (c) => c && {
    id: String(c.team?.id ?? c.id ?? ""),
    name: c.team?.shortDisplayName || c.team?.name || c.team?.displayName || "",
    abbr: c.team?.abbreviation || "",
    score: c.score ?? "0",
    logo: c.team?.logo || "",
  };
  const home = side(cs.find((c) => c.homeAway === "home") || cs[0]);
  const away = side(cs.find((c) => c.homeAway === "away") || cs[1]);
  if (!home || !away) return null;
  const t = (comp.status || e.status || {}).type || {};
  // Postponed or cancelled games are filed under "post" but were never played.
  const off = t.completed !== true && /POSTPONED|SUSPENDED|CANCEL|ABANDONED/.test(t.name || "");
  const state = off ? "off" : t.state === "in" ? "in" : t.state === "post" ? "post" : "pre";
  return { id: String(e.id), date: Date.parse(e.date) || 0, state, status: t.shortDetail || t.detail || "", home, away };
}


// ---------- OpenLigaDB (3. Liga) ----------

function utc(s) {
  if (!s) return 0;
  return Date.parse(/[zZ]|[+-]\d\d:?\d\d$/.test(s) ? s : s + "Z") || 0;
}

async function openliga(code, budget) {
  const c = new Date();
  const season = c.getUTCMonth() + 1 >= 7 ? c.getUTCFullYear() : c.getUTCFullYear() - 1;
  budget.left--;
  const r = await fetch(`https://api.openligadb.de/getmatchdata/${code}/${season}`, { cf: { cacheTtl: 8 } });
  if (!r.ok) return [];
  const list = await r.json();
  const now = Date.now();
  const out = [];
  for (const m of list) {
    const kickoff = utc(m.matchDateTimeUTC);
    if (!kickoff || kickoff < now - DAY || kickoff > now + DAY) continue;
    const finished = m.matchIsFinished === true;
    const results = m.matchResults || [];
    const goals = m.goals || [];
    const elapsed = now - kickoff;
    const played = results.length > 0 || goals.length > 0;
    const state = finished || (elapsed >= 4 * 3600000 && played) ? "post" : elapsed >= 0 && elapsed < 4 * 3600000 ? "in" : "pre";
    // The latest score is the goal with the most goals in it; while a match runs, "matchResults" only holds half-time.
    const total = (g) => (g.scoreTeam1 ?? 0) + (g.scoreTeam2 ?? 0);
    const lastGoal = goals.reduce((best, g) => (!best || total(g) >= total(best) ? g : best), null);
    const end = results.find((x) => x.resultTypeID === 2);
    const half = results[results.length - 1];
    const useGoal = lastGoal && (!half || total(lastGoal) >= (half.pointsTeam1 ?? 0) + (half.pointsTeam2 ?? 0));
    const s1 = end?.pointsTeam1 ?? (useGoal ? lastGoal.scoreTeam1 : half?.pointsTeam1) ?? 0;
    const s2 = end?.pointsTeam2 ?? (useGoal ? lastGoal.scoreTeam2 : half?.pointsTeam2) ?? 0;
    const minute = Math.floor((now - kickoff) / 60000);
    const status = state === "post" ? "FT" : state === "in" ? (minute > 45 && minute < 62 ? "HT" : `${Math.min(90, minute > 61 ? minute - 15 : minute)}'`) : "";
    const side = (t, score) => ({ id: String(t.teamId), name: t.shortName || t.teamName || "", abbr: (t.shortName || t.teamName || "").slice(0, 3).toUpperCase(), score: String(state === "pre" ? 0 : score), logo: t.teamIconUrl || "" });
    out.push({ id: String(m.matchID), date: kickoff, state, status, home: side(m.team1 || {}, s1), away: side(m.team2 || {}, s2) });
  }
  return out;
}

// ---------- BBL (easycredit-bbl.de, data embedded in the page) ----------

const BBL = "https://www.easycredit-bbl.de";

const BBL_SHORT = {
  FCB: "München", BER: "ALBA Berlin", ULM: "Ulm", LUD: "Ludwigsburg", BON: "Bonn", OLD: "Oldenburg", "WÜR": "Würzburg", WUE: "Würzburg",
  HAM: "Hamburg", HAG: "Hagen", BRA: "Braunschweig", BAM: "Bamberg", CHE: "Chemnitz", "GÖT": "Göttingen", GOE: "Göttingen",
  HEI: "Heidelberg", VEC: "Vechta", BAY: "Bayreuth", WEI: "Weißenfels", MBC: "Weißenfels", TRI: "Trier", JEN: "Jena",
  ROS: "Rostock", HRO: "Rostock", MIT: "Mitteldeutscher BC", FRA: "Frankfurt", BHV: "Bremerhaven",
};

function bblShort(name, tlc) {
  const known = BBL_SHORT[(tlc || "").toUpperCase()];
  if (known) return known;
  const last = (name || "").split(" ").pop() || name || "";
  return last === last.toUpperCase() && last.length > 3 ? last[0] + last.slice(1).toLowerCase() : last;
}

async function bblProps(path, budget) {
  budget.left--;
  const r = await fetch(BBL + path, { cf: { cacheTtl: 5 } });
  if (!r.ok) return null;
  const html = await r.text();
  const marker = '<script id="__NEXT_DATA__" type="application/json">';
  const i = html.indexOf(marker);
  if (i < 0) return null;
  const j = html.indexOf("</script>", i);
  try { return JSON.parse(html.slice(i + marker.length, j)).props.pageProps; } catch { return null; }
}

function bblState(s) {
  s = String(s || "").toUpperCase();
  if (["LIVE", "RUNNING", "IN_PROGRESS"].includes(s)) return "in";
  if (["OFFICIAL", "ENDED", "FINISHED", "POST", "FINAL"].includes(s)) return "post";
  return "pre";
}

function bblGame(g) {
  const state = bblState(g.status);
  const res = g.result || {};
  const side = (t, score) => ({
    id: String(t?.teamId ?? t?.id ?? ""), name: bblShort(t?.name || t?.nameFull, t?.tlc), abbr: t?.tlc || "",
    score: String(score ?? 0), logo: t?.logoUrl || "",
  });
  let status = "";
  if (state === "post") status = String(res.latestPeriod || "").startsWith("OT") ? "Final/OT" : "Final";
  else if (state === "in") {
    const clock = g.gameTime ? String(g.gameTime).slice(-5) : "";
    status = [res.latestPeriod || "", clock === "00:00" ? "" : clock].filter(Boolean).join(" · ") || "Live";
  }
  return {
    id: String(g.id), date: utc((g.scheduledTime || "").replace(".000Z", "Z")), state, status,
    home: side(g.homeTeam, res.homeTeamFinalScore), away: side(g.guestTeam, res.guestTeamFinalScore),
  };
}

async function bbl(budget) {
  const props = await bblProps("/saison/aktuelle-spiele", budget);
  const w = Object.values(props?.preloadedWidgetData || {})[0] || {};
  const items = [...(w.finishedGames?.items || []), ...(w.scheduledGames?.items || [])];
  const now = Date.now();
  const out = [];
  for (const item of items) {
    const g = bblGame(item);
    if (!g.date || g.date < now - DAY || g.date > now + DAY) continue;
    // The list lags: a game that should have started is checked on its own page.
    if ((g.state === "in" || (g.state === "pre" && g.date <= now && g.date > now - 4 * 3600000)) && budget.left > 5) {
      const detail = await bblProps(`/spiele/${g.id}`, budget);
      if (detail?.initialGameData) {
        const d = bblGame(detail.initialGameData);
        out.push(g.state === "pre" && d.state === "pre" ? g : d);
      }
      else out.push(g);
    } else out.push(g);
  }
  return out;
}

// ---------- EuroLeague (api-live.euroleague.net, live scores from live.euroleague.net) ----------

// The clubs' own names (the same list as the app's).
const EURO_CLUBS = {
  IST: "Anadolu Efes", MIL: "Olimpia Milano", BES: "Beşiktaş", RED: "Crvena zvezda", DUB: "Dubai", BAR: "FC Barcelona",
  MUN: "Bayern München", ULK: "Fenerbahçe", HTA: "Hapoel Tel Aviv", BAS: "Baskonia", ASV: "ASVEL", TEL: "Maccabi Tel Aviv",
  OLY: "Olympiakos", PAN: "Panathinaikos", PRS: "Paris Basketball", PAR: "Partizan", MAD: "Real Madrid", PAM: "Valencia Basket",
  VIR: "Virtus Bologna", ZAL: "Žalgiris", MCO: "AS Monaco",
};

async function euroleague(code, budget) {
  const c = new Date();
  const season = `${code}${c.getUTCMonth() + 1 >= 7 ? c.getUTCFullYear() : c.getUTCFullYear() - 1}`;
  budget.left--;
  const r = await fetch(`https://api-live.euroleague.net/v2/competitions/${code}/seasons/${season}/games`, { cf: { cacheTtl: 300 } });
  if (!r.ok) return [];
  const list = (await r.json()).data || [];
  const now = Date.now();
  const out = [];
  for (const m of list) {
    const tip = Date.parse(m.utcDate) || 0;
    if (!tip || tip < now - DAY || tip > now + DAY) continue;
    const side = (t, score) => ({
      id: String(t?.club?.code ?? ""), name: EURO_CLUBS[t?.club?.code] || t?.club?.abbreviatedName || t?.club?.name || "", abbr: t?.club?.tvCode || "",
      score: String(score ?? 0), logo: t?.club?.images?.crest || "",
    });
    let state = m.played ? "post" : "pre";
    let a = m.played ? m.local?.score : 0, b = m.played ? m.road?.score : 0;
    let status = m.played ? "Final" : "";
    // A game that should be on: the live header has the score.
    if (!m.played && tip <= now && tip > now - 4 * 3600000 && budget.left > 0) {
      budget.left--;
      try {
        const h = await (await fetch(`https://live.euroleague.net/api/Header?gamecode=${m.gameCode}&seasoncode=${season}`, { cf: { cacheTtl: 8 } })).json();
        const x = Number(h.ScoreA) || 0, y = Number(h.ScoreB) || 0;
        if (h.Live || x + y > 0) {
          a = x; b = y;
          state = h.Live ? "in" : "post";
          const clock = h.RemainingPartialTime && h.RemainingPartialTime !== "00:00" ? h.RemainingPartialTime : "";
          status = h.Live ? [String(h.Quarter || "").trim(), clock].filter(Boolean).join(" · ") || "Live" : "Final";
        }
      } catch { /* not started yet */ }
    }
    out.push({ id: String(m.gameCode), date: tip, state, status, home: side(m.local, a), away: side(m.road, b) });
  }
  return out;
}
