// Pure data model for the OmaLidom bar widget.
// Parses and bounds responses from MLB Stats API (leagueId=131, LIDOM),
// normalizes team metadata, and sanitizes all external text before it reaches
// QML or Omarchy shell sinks.

var LIDOM_LEAGUE_ID = 131;
var LIDOM_SPORT_ID = 17;
var MAX_PAYLOAD_BYTES = 524288;
var MAX_DATES = 21;
var MAX_GAMES_PER_DATE = 16;
var MAX_TOTAL_GAMES = 64;
var MAX_STANDINGS_TEAMS = 12;

var TEAM_DIRECTORY = {
  "667": { abbr: "AGU", name: "Águilas Cibaeñas", shortName: "Águilas", venue: "Estadio Cibao", city: "Santiago" },
  "668": { abbr: "TOR", name: "Toros del Este", shortName: "Toros", venue: "Estadio Francisco Micheli", city: "La Romana" },
  "669": { abbr: "EST", name: "Estrellas Orientales", shortName: "Estrellas", venue: "Estadio Tetelo Vargas", city: "San Pedro de Macorís" },
  "670": { abbr: "GIG", name: "Gigantes del Cibao", shortName: "Gigantes", venue: "Estadio Julián Javier", city: "San Francisco de Macorís" },
  "671": { abbr: "ESC", name: "Leones del Escogido", shortName: "Escogido", venue: "Estadio Quisqueya Juan Marichal", city: "Santo Domingo" },
  "672": { abbr: "LIC", name: "Tigres del Licey", shortName: "Licey", venue: "Estadio Quisqueya Juan Marichal", city: "Santo Domingo" }
};

var ABBR_ORDER = ["AGU", "ESC", "EST", "GIG", "LIC", "TOR"];

// Neutralize angle brackets, control characters, and excessive length so
// untrusted API/network strings cannot trigger Qt AutoText rich-text parsing
// inside shared tooltips or desktop notifications.
function sanitizeText(value, maxLen) {
  var limit = (typeof maxLen === "number" && maxLen > 0) ? Math.floor(maxLen) : 120;
  var text = String(value === undefined || value === null ? "" : value);
  text = text.replace(/[\u0000-\u001F\u007F]/g, " ");
  text = text.replace(/</g, "‹").replace(/>/g, "›");
  text = text.replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "");
  if (text.length > limit) text = text.slice(0, Math.max(1, limit - 1)) + "…";
  return text;
}

function sanitizeAbbr(value) {
  var cleaned = sanitizeText(value, 8).toUpperCase().replace(/[^A-Z0-9]/g, "");
  return cleaned.slice(0, 5);
}

function clampInt(value, fallback) {
  var n = parseInt(String(value), 10);
  return isFinite(n) ? n : fallback;
}

function nonNegIntOrNull(value) {
  if (value === undefined || value === null || value === "") return null;
  var n = Number(value);
  if (!isFinite(n) || n < 0 || n > 999) return null;
  return Math.floor(n);
}

function pad2(n) {
  var num = Math.floor(Number(n) || 0);
  return num < 10 ? "0" + num : String(num);
}

function localDateKey(dateObj) {
  if (!(dateObj instanceof Date) || isNaN(dateObj.getTime())) return "";
  return dateObj.getFullYear() + "-" + pad2(dateObj.getMonth() + 1) + "-" + pad2(dateObj.getDate());
}

function parseIsoDateKey(key) {
  var m = String(key || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return null;
  var d = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), 12, 0, 0, 0);
  return isNaN(d.getTime()) ? null : d;
}

function shiftDateKey(baseDate, offsetDays) {
  var d = new Date(baseDate.getTime());
  d.setHours(12, 0, 0, 0);
  d.setDate(d.getDate() + offsetDays);
  return localDateKey(d);
}

function winterSeasonYear(nowDate) {
  var d = (nowDate instanceof Date && !isNaN(nowDate.getTime())) ? nowDate : new Date();
  // LIDOM winter season starts in October and ends in January/February.
  // Jan-Aug belongs to the season that opened in the prior calendar year.
  return d.getMonth() < 8 ? d.getFullYear() - 1 : d.getFullYear();
}

function scheduleRange(nowDate) {
  var d = (nowDate instanceof Date && !isNaN(nowDate.getTime())) ? nowDate : new Date();
  return {
    startDate: shiftDateKey(d, -3),
    endDate: shiftDateKey(d, 6)
  };
}

function scheduleUrl(nowDate) {
  var range = scheduleRange(nowDate);
  return "https://statsapi.mlb.com/api/v1/schedule"
    + "?sportId=" + LIDOM_SPORT_ID
    + "&leagueId=" + LIDOM_LEAGUE_ID
    + "&startDate=" + encodeURIComponent(range.startDate)
    + "&endDate=" + encodeURIComponent(range.endDate)
    + "&hydrate=linescore,team,venue,probablePitcher,decisions";
}

function standingsUrl(nowDate) {
  var season = winterSeasonYear(nowDate);
  return "https://statsapi.mlb.com/api/v1/standings"
    + "?leagueId=" + LIDOM_LEAGUE_ID
    + "&season=" + encodeURIComponent(String(season))
    + "&standingsTypes=regularSeason,postseason";
}

function rosterUrl(teamId, nowDate) {
  var id = clampInt(teamId, 0);
  if (id <= 0) return "";
  var season = winterSeasonYear(nowDate);
  return "https://statsapi.mlb.com/api/v1/teams/" + encodeURIComponent(String(id))
    + "/roster?season=" + encodeURIComponent(String(season))
    + "&rosterType=active";
}

function teamIdForAbbr(abbr) {
  var key = sanitizeAbbr(abbr);
  var ids = Object.keys(TEAM_DIRECTORY);
  for (var i = 0; i < ids.length; i++) {
    if (TEAM_DIRECTORY[ids[i]].abbr === key) return clampInt(ids[i], 0);
  }
  return 0;
}

function parseRoster(rawText) {
  var empty = { ok: false, teamId: 0, pitchers: [], hitters: [] };
  var raw = String(rawText || "");
  if (!raw || raw.length > MAX_PAYLOAD_BYTES) return empty;
  var data;
  try { data = JSON.parse(raw); } catch (e) { return empty; }
  if (!data || typeof data !== "object" || !Array.isArray(data.roster)) return empty;

  var pitchers = [];
  var hitters = [];
  var list = data.roster.slice(0, 60);
  for (var i = 0; i < list.length; i++) {
    var entry = list[i];
    if (!entry || typeof entry !== "object") continue;
    var person = (entry.person && typeof entry.person === "object") ? entry.person : {};
    var name = sanitizeText(person.fullName || "", 48);
    if (!name) continue;
    var pos = (entry.position && typeof entry.position === "object") ? entry.position : {};
    var posAbbr = (sanitizeAbbr(pos.abbreviation || "") || "—");
    var posType = sanitizeText(pos.type || "", 16);
    var jersey = sanitizeText(entry.jerseyNumber || "", 4);
    var id = clampInt(person.id, 0);

    var item = {
      id: id,
      name: name,
      shortName: shortPersonName(name),
      jersey: jersey,
      position: posAbbr || "—",
      posType: posType
    };

    var isPitcher = posAbbr === "P" || posType === "Pitcher";
    if (isPitcher) pitchers.push(item);
    else hitters.push(item);
  }

  // stable sort by position then name
  function byName(a,b){ return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0); }
  pitchers.sort(byName);
  hitters.sort(byName);

  return { ok: true, teamId: 0, pitchers: pitchers, hitters: hitters, count: pitchers.length + hitters.length };
}

function resolveTeamInfo(teamObj) {
  var t = (teamObj && typeof teamObj === "object") ? teamObj : {};
  var idStr = t.id !== undefined && t.id !== null ? String(clampInt(t.id, -1)) : "";
  var known = TEAM_DIRECTORY[idStr] || null;
  var rawAbbr = sanitizeAbbr(t.abbreviation || (known ? known.abbr : ""));
  var rawName = sanitizeText(t.name || t.teamName || "", 60);
  var rawShort = sanitizeText(t.shortName || t.teamName || rawName, 32);

  if (known) {
    return {
      id: Number(idStr),
      abbr: known.abbr,
      name: known.name,
      shortName: known.shortName,
      venue: known.venue
    };
  }
  return {
    id: clampInt(t.id, 0),
    abbr: rawAbbr || rawShort.slice(0, 3).toUpperCase() || "TBD",
    name: rawName || rawAbbr || "TBD",
    shortName: rawShort || rawAbbr || "TBD",
    venue: ""
  };
}

function classifyGameState(statusObj) {
  var s = (statusObj && typeof statusObj === "object") ? statusObj : {};
  var abstractState = sanitizeText(s.abstractGameState, 24);
  var codedState = sanitizeText(s.codedGameState, 8).toUpperCase();
  var detailedState = sanitizeText(s.detailedState, 40);
  var statusCode = sanitizeText(s.statusCode, 8).toUpperCase();

  if (codedState === "D" || statusCode.indexOf("D") === 0 || /postponed/i.test(detailedState)) {
    return { kind: "postponed", detailKey: "status.postponed", startTimeTBD: !!s.startTimeTBD };
  }
  if (codedState === "C" || /cancel/i.test(detailedState)) {
    return { kind: "postponed", detailKey: "status.cancelled", startTimeTBD: !!s.startTimeTBD };
  }
  if (/suspend/i.test(detailedState)) {
    return { kind: "postponed", detailKey: "status.suspended", startTimeTBD: !!s.startTimeTBD };
  }
  if (abstractState === "Live") {
    var delayed = /delay/i.test(detailedState);
    return { kind: "live", detailKey: delayed ? "status.delayed" : "", startTimeTBD: !!s.startTimeTBD };
  }
  if (abstractState === "Final" || codedState === "F" || codedState === "O") {
    return { kind: "final", detailKey: "status.final", startTimeTBD: false };
  }
  return { kind: "upcoming", detailKey: "", startTimeTBD: !!s.startTimeTBD };
}

function parseTeamSide(sideObj) {
  var s = (sideObj && typeof sideObj === "object") ? sideObj : {};
  var info = resolveTeamInfo(s.team);
  var rec = (s.leagueRecord && typeof s.leagueRecord === "object") ? s.leagueRecord : {};
  var wins = nonNegIntOrNull(rec.wins);
  var losses = nonNegIntOrNull(rec.losses);
  var pitcher = (s.probablePitcher && typeof s.probablePitcher === "object")
    ? sanitizeText(s.probablePitcher.fullName || "", 48) : "";

  return {
    id: info.id,
    abbr: info.abbr,
    name: info.name,
    shortName: info.shortName,
    score: nonNegIntOrNull(s.score),
    isWinner: s.isWinner === true,
    wins: wins,
    losses: losses,
    recordText: (wins !== null && losses !== null) ? (wins + "-" + losses) : "",
    probablePitcher: pitcher
  };
}

function parsePersonName(obj) {
  if (!obj || typeof obj !== "object") return "";
  return sanitizeText(obj.fullName || obj.lastFirstName || obj.name || "", 48);
}

function parseLiveMatchup(linescoreObj) {
  var ls = (linescoreObj && typeof linescoreObj === "object") ? linescoreObj : {};
  var offense = (ls.offense && typeof ls.offense === "object") ? ls.offense : {};
  var defense = (ls.defense && typeof ls.defense === "object") ? ls.defense : {};

  var batter = parsePersonName(offense.batter);
  var pitcher = parsePersonName(defense.pitcher);
  var onDeck = parsePersonName(offense.onDeck);
  var inHole = parsePersonName(offense.inHole);

  var first = !!(offense.first && typeof offense.first === "object" && offense.first.id);
  var second = !!(offense.second && typeof offense.second === "object" && offense.second.id);
  var third = !!(offense.third && typeof offense.third === "object" && offense.third.id);

  var balls = nonNegIntOrNull(ls.balls);
  var strikes = nonNegIntOrNull(ls.strikes);
  var outs = nonNegIntOrNull(ls.outs);

  return {
    batter: batter,
    pitcher: pitcher,
    onDeck: onDeck,
    inHole: inHole,
    bases: { first: first, second: second, third: third },
    balls: balls !== null ? Math.min(4, balls) : null,
    strikes: strikes !== null ? Math.min(3, strikes) : null,
    outs: outs !== null ? Math.min(3, outs) : null
  };
}

function parseDecisions(decisionsObj) {
  var d = (decisionsObj && typeof decisionsObj === "object") ? decisionsObj : {};
  return {
    winner: parsePersonName(d.winner),
    loser: parsePersonName(d.loser),
    save: parsePersonName(d.save)
  };
}

function parseInningState(linescoreObj) {
  var ls = (linescoreObj && typeof linescoreObj === "object") ? linescoreObj : {};
  var currentInning = nonNegIntOrNull(ls.currentInning);
  var inningState = sanitizeText(ls.inningState || "", 16);
  var outs = nonNegIntOrNull(ls.outs);
  var awayStats = ls.teams && ls.teams.away ? ls.teams.away : {};
  var homeStats = ls.teams && ls.teams.home ? ls.teams.home : {};
  var matchup = parseLiveMatchup(ls);
  var rawInnings = Array.isArray(ls.innings) ? ls.innings.slice(0, 20) : [];
  var innings = [];
  for (var i = 0; i < rawInnings.length; i++) {
    var inn = rawInnings[i];
    if (!inn || typeof inn !== "object") continue;
    var num = nonNegIntOrNull(inn.num);
    if (!num) continue;
    var awayInn = (inn.away && typeof inn.away === "object") ? inn.away : {};
    var homeInn = (inn.home && typeof inn.home === "object") ? inn.home : {};
    innings.push({
      num: num,
      awayRuns: nonNegIntOrNull(awayInn.runs),
      homeRuns: nonNegIntOrNull(homeInn.runs)
    });
  }

  return {
    inning: currentInning,
    inningState: inningState,
    outs: outs !== null ? Math.min(3, outs) : null,
    awayHits: nonNegIntOrNull(awayStats.hits),
    homeHits: nonNegIntOrNull(homeStats.hits),
    awayErrors: nonNegIntOrNull(awayStats.errors),
    homeErrors: nonNegIntOrNull(homeStats.errors),
    awayLOB: nonNegIntOrNull(awayStats.leftOnBase),
    homeLOB: nonNegIntOrNull(homeStats.leftOnBase),
    innings: innings,
    matchup: matchup
  };
}

function parseSchedule(rawText) {
  var empty = { ok: false, live: [], upcoming: [], results: [], allGames: [] };
  var raw = String(rawText || "");
  if (!raw || raw.length > MAX_PAYLOAD_BYTES) return empty;

  var data;
  try {
    data = JSON.parse(raw);
  } catch (e) {
    return empty;
  }
  if (!data || typeof data !== "object" || !Array.isArray(data.dates)) return empty;

  var seenPks = {};
  var live = [];
  var upcoming = [];
  var results = [];
  var allGames = [];

  var dates = data.dates.slice(0, MAX_DATES);
  for (var di = 0; di < dates.length; di++) {
    var dateEntry = dates[di];
    if (!dateEntry || typeof dateEntry !== "object" || !Array.isArray(dateEntry.games)) continue;
    var officialDate = sanitizeText(dateEntry.date || "", 10);
    var games = dateEntry.games.slice(0, MAX_GAMES_PER_DATE);

    for (var gi = 0; gi < games.length; gi++) {
      if (allGames.length >= MAX_TOTAL_GAMES) break;
      var g = games[gi];
      if (!g || typeof g !== "object" || !g.teams) continue;

      var pk = clampInt(g.gamePk, 0);
      if (pk <= 0 || seenPks[pk]) continue;
      seenPks[pk] = true;

      var parsedMs = Date.parse(String(g.gameDate || ""));
      var validTime = isFinite(parsedMs);
      var localKey = validTime ? localDateKey(new Date(parsedMs)) : officialDate;
      if (!/^\d{4}-\d{2}-\d{2}$/.test(localKey)) localKey = officialDate;

      var away = parseTeamSide(g.teams.away);
      var home = parseTeamSide(g.teams.home);
      var state = classifyGameState(g.status);
      var line = parseInningState(g.linescore);
      var decisions = parseDecisions(g.decisions);
      var gameType = sanitizeText(g.gameType || "R", 4).toUpperCase();
      var venueRaw = g.venue && g.venue.name ? sanitizeText(g.venue.name, 64) : "";
      var homeDir = TEAM_DIRECTORY[String(home.id)];
      var venue = (homeDir && homeDir.venue) ? homeDir.venue : venueRaw;
      var reason = g.status && g.status.reason ? sanitizeText(g.status.reason, 48) : "";

      // If API marks neither team isWinner on a final game, infer from scores.
      if (state.kind === "final" && away.score !== null && home.score !== null && !away.isWinner && !home.isWinner) {
        if (away.score > home.score) away.isWinner = true;
        else if (home.score > away.score) home.isWinner = true;
      }

      var item = {
        gamePk: pk,
        gameType: gameType,
        gameDate: validTime ? String(g.gameDate) : "",
        gameDateMs: validTime ? parsedMs : 0,
        dateKey: localKey,
        officialDate: sanitizeText(g.officialDate || officialDate, 10),
        kind: state.kind,
        detailKey: state.detailKey,
        startTimeTBD: state.startTimeTBD,
        reason: reason,
        doubleHeader: g.doubleHeader === "Y" || g.doubleHeader === "S",
        gameNumber: clampInt(g.gameNumber, 1),
        venue: venue,
        away: away,
        home: home,
        linescore: line,
        decisions: decisions
      };

      allGames.push(item);
      if (state.kind === "live") live.push(item);
      else if (state.kind === "upcoming") upcoming.push(item);
      else results.push(item);
    }
  }

  return {
    ok: true,
    live: live,
    upcoming: upcoming,
    results: results,
    allGames: allGames
  };
}

function sortGamesForDisplay(scheduleObj, favoriteAbbr) {
  var fav = sanitizeAbbr(favoriteAbbr);
  var s = scheduleObj || { live: [], upcoming: [], results: [] };

  function favScore(g) {
    if (!fav) return 0;
    return (g.away.abbr === fav || g.home.abbr === fav) ? 1 : 0;
  }

  var live = (s.live || []).slice().sort(function(a, b) {
    var f = favScore(b) - favScore(a);
    return f !== 0 ? f : a.gameDateMs - b.gameDateMs;
  });

  var upcoming = (s.upcoming || []).slice().sort(function(a, b) {
    if (a.dateKey !== b.dateKey) return a.dateKey < b.dateKey ? -1 : 1;
    var f = favScore(b) - favScore(a);
    if (f !== 0) return f;
    return a.gameDateMs - b.gameDateMs;
  });

  var results = (s.results || []).slice().sort(function(a, b) {
    if (a.dateKey !== b.dateKey) return a.dateKey > b.dateKey ? -1 : 1;
    var f = favScore(b) - favScore(a);
    if (f !== 0) return f;
    return b.gameDateMs - a.gameDateMs;
  });

  return { live: live, upcoming: upcoming, results: results };
}

function parseStandings(rawText) {
  var empty = { ok: false, phase: "regular", qualifyCount: 4, teams: [] };
  var raw = String(rawText || "");
  if (!raw || raw.length > MAX_PAYLOAD_BYTES) return empty;

  var data;
  try {
    data = JSON.parse(raw);
  } catch (e) {
    return empty;
  }
  if (!data || typeof data !== "object" || !Array.isArray(data.records)) return empty;

  var chosen = null;
  var phase = "regular";
  var qualifyCount = 4;

  // Prefer active postseason (Round Robin or Final Series) when present.
  for (var i = 0; i < data.records.length; i++) {
    var rec = data.records[i];
    if (!rec || !Array.isArray(rec.teamRecords) || rec.teamRecords.length === 0) continue;
    if (rec.standingsType === "postseason") {
      chosen = rec;
      if (rec.roundRobin && String(rec.roundRobin.status) === "true") {
        phase = "roundRobin";
        qualifyCount = clampInt(rec.roundRobin.advance, 2);
      } else if (rec.teamRecords.length <= 2) {
        phase = "final";
        qualifyCount = 1;
      } else {
        phase = "roundRobin";
        qualifyCount = 2;
      }
      break;
    }
  }

  if (!chosen) {
    for (var j = 0; j < data.records.length; j++) {
      var reg = data.records[j];
      if (reg && Array.isArray(reg.teamRecords) && reg.teamRecords.length > 0) {
        chosen = reg;
        phase = "regular";
        qualifyCount = 4;
        break;
      }
    }
  }

  if (!chosen) return empty;

  var rawRows = chosen.teamRecords.slice(0, MAX_STANDINGS_TEAMS);
  var teams = [];
  for (var k = 0; k < rawRows.length; k++) {
    var tr = rawRows[k];
    if (!tr || typeof tr !== "object") continue;
    var info = resolveTeamInfo(tr.team);
    var wins = nonNegIntOrNull(tr.wins);
    var losses = nonNegIntOrNull(tr.losses);
    if (wins === null || losses === null) continue;

    var streakObj = (tr.streak && typeof tr.streak === "object") ? tr.streak : {};
    var streakType = sanitizeText(streakObj.streakType || "", 12).toLowerCase();
    var streakNum = nonNegIntOrNull(streakObj.streakNumber);

    var lgb = sanitizeText(tr.leagueGamesBack || tr.divisionGamesBack || "-", 8);
    var pct = sanitizeText(tr.winningPercentage || ".000", 8);
    var rank = clampInt(tr.leagueRank, k + 1);

    teams.push({
      rank: rank,
      id: info.id,
      abbr: info.abbr,
      name: info.name,
      shortName: info.shortName,
      wins: wins,
      losses: losses,
      pct: pct,
      gb: lgb,
      streakType: streakType,
      streakNumber: streakNum,
      clinched: tr.clinched === true,
      diff: wins - losses
    });
  }

  teams.sort(function(a, b) {
    if (a.rank !== b.rank) return a.rank - b.rank;
    return b.diff - a.diff;
  });

  // Fallback GB calculation if API left leagueGamesBack blank or "-" for everyone.
  if (teams.length > 0) {
    var leaderDiff = teams[0].diff;
    for (var m = 0; m < teams.length; m++) {
      teams[m].rank = m + 1;
      if (!teams[m].gb || (m > 0 && teams[m].gb === "-" && teams[m].diff !== leaderDiff)) {
        var gbVal = (leaderDiff - teams[m].diff) / 2;
        teams[m].gb = gbVal <= 0 ? "-" : gbVal.toFixed(1);
      }
    }
  }

  return {
    ok: true,
    phase: phase,
    qualifyCount: qualifyCount,
    teams: teams
  };
}

function inningArrow(inningState) {
  var s = String(inningState || "").toLowerCase();
  if (s === "top") return "▲";
  if (s === "bottom") return "▼";
  if (s === "middle") return "◆";
  if (s === "end") return "■";
  return "";
}

function formatLiveInningShort(linescore) {
  if (!linescore || !linescore.inning) return "";
  var arrow = inningArrow(linescore.inningState);
  return (arrow ? arrow : "") + String(linescore.inning);
}

function formatCount(linescore) {
  if (!linescore || !linescore.matchup) return "";
  var m = linescore.matchup;
  if (m.balls === null || m.strikes === null) return "";
  return String(m.balls) + "-" + String(m.strikes);
}

function basesOccupied(matchup) {
  if (!matchup || !matchup.bases) return 0;
  var b = matchup.bases;
  return (b.first ? 1 : 0) + (b.second ? 1 : 0) + (b.third ? 1 : 0);
}

function shortPersonName(name) {
  var clean = sanitizeText(name, 48);
  if (!clean) return "";
  var parts = clean.split(" ").filter(function(p) { return p.length > 0; });
  if (parts.length <= 2) return clean;
  // Keep first initial + last two surnames/last name for compactness
  return parts[0].charAt(0) + ". " + parts.slice(1).join(" ");
}

function probablePitchersText(game) {
  if (!game) return "";
  var a = game.away && game.away.probablePitcher ? shortPersonName(game.away.probablePitcher) : "";
  var h = game.home && game.home.probablePitcher ? shortPersonName(game.home.probablePitcher) : "";
  if (a && h) return a + " vs " + h;
  return a || h || "";
}

function formatGameCompact(game, todayKey, formatShortTime, tFn, formatWeekday, formatNumFn) {
  if (!game) return "";
  var away = game.away.abbr;
  var home = game.home.abbr;
  var fmtNum = typeof formatNumFn === "function" ? formatNumFn : function(v) { return String(v); };

  if (game.kind === "live") {
    var aScore = game.away.score !== null ? fmtNum(game.away.score) : fmtNum(0);
    var hScore = game.home.score !== null ? fmtNum(game.home.score) : fmtNum(0);
    var inn = formatLiveInningShort(game.linescore);
    return away + " " + aScore + "-" + hScore + " " + home + (inn ? (" " + inn) : "");
  }

  if (game.kind === "final") {
    var aw = game.away.score !== null ? fmtNum(game.away.score) : fmtNum(0);
    var hm = game.home.score !== null ? fmtNum(game.home.score) : fmtNum(0);
    var extra = "";
    if (game.linescore && game.linescore.inning && game.linescore.inning !== 9) {
      var tpl = tFn ? tFn("status.finalInnings") : "F/%1";
      extra = " · " + tpl.replace("%1", fmtNum(game.linescore.inning));
    }
    return away + " " + aw + "-" + hm + " " + home + extra;
  }

  if (game.kind === "postponed") {
    var tag = tFn ? tFn(game.detailKey || "status.postponed") : "Postponed";
    return away + " vs " + home + " · " + tag;
  }

  var timeStr = game.startTimeTBD
    ? (tFn ? tFn("status.tbd") : "TBD")
    : (formatShortTime ? formatShortTime(game.gameDateMs) : "");
  var dayPrefix = (game.dateKey === todayKey)
    ? ""
    : ((typeof formatWeekday === "function" ? formatWeekday(game.dateKey) : shortWeekdayForKey(game.dateKey)) + " ");
  return away + "@" + home + (dayPrefix || timeStr ? (" " + dayPrefix + timeStr) : "");
}

function shortWeekdayForKey(dateKey) {
  var d = parseIsoDateKey(dateKey);
  if (!d) return "";
  var days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
  return days[d.getDay()] || "";
}

function buildSpotlightGames(sortedGames, todayKey) {
  var g = sortedGames || { live: [], upcoming: [], results: [] };
  var out = [];
  var seen = {};

  function pushList(list) {
    for (var i = 0; i < list.length; i++) {
      var item = list[i];
      if (!item || seen[item.gamePk]) continue;
      seen[item.gamePk] = true;
      out.push(item);
    }
  }

  if (g.live.length > 0) {
    pushList(g.live);
    return out;
  }

  // If there are games today (either final results from today or upcoming today),
  // put today's games first, followed by the next upcoming or latest result.
  var todayResults = [];
  var todayUpcoming = [];
  for (var r = 0; r < g.results.length; r++) {
    if (g.results[r].dateKey === todayKey) todayResults.push(g.results[r]);
  }
  for (var u = 0; u < g.upcoming.length; u++) {
    if (g.upcoming[u].dateKey === todayKey) todayUpcoming.push(g.upcoming[u]);
  }

  pushList(todayUpcoming);
  pushList(todayResults);
  pushList(g.results.slice(0, 3));
  pushList(g.upcoming.slice(0, 3));
  return out;
}

function groupGamesByDate(games, excludeDateKey, maxGroups) {
  var groups = [];
  var byKey = {};
  var list = Array.isArray(games) ? games : [];
  var limit = (typeof maxGroups === "number" && maxGroups > 0) ? Math.floor(maxGroups) : 0;

  for (var i = 0; i < list.length; i++) {
    var g = list[i];
    if (!g) continue;
    var key = g.dateKey || g.officialDate || "unknown";
    if (excludeDateKey && key === excludeDateKey) continue;
    if (!byKey[key]) {
      if (limit > 0 && groups.length >= limit) continue;
      byKey[key] = { dateKey: key, games: [] };
      groups.push(byKey[key]);
    }
    byKey[key].games.push(g);
  }
  return groups;
}

function gamesForDate(sortedGames, dateKey) {
  var s = sortedGames || { upcoming: [], results: [] };
  var out = [];
  var i;
  for (i = 0; i < (s.upcoming || []).length; i++) {
    if (s.upcoming[i].dateKey === dateKey) out.push(s.upcoming[i]);
  }
  for (i = 0; i < (s.results || []).length; i++) {
    if (s.results[i].dateKey === dateKey) out.push(s.results[i]);
  }
  return out;
}
