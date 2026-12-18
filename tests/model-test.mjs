import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";

const pluginDir = path.resolve(import.meta.dirname, "..");
const modelSrc = fs.readFileSync(path.join(pluginDir, "LidomModel.js"), "utf8");

function loadModel() {
  const ctx = {
    Date,
    Math,
    Number,
    String,
    Array,
    Object,
    JSON,
    RegExp,
    isFinite,
    isNaN,
    parseInt,
    parseFloat,
    encodeURIComponent
  };
  vm.createContext(ctx);
  vm.runInContext(modelSrc, ctx, { filename: "LidomModel.js" });
  return ctx;
}

const Model = loadModel();

// 1. Season calculation across year boundary
assert.equal(Model.winterSeasonYear(new Date(2026, 11, 10)), 2026); // Dec 2026
assert.equal(Model.winterSeasonYear(new Date(2027, 0, 15)), 2026);  // Jan 2027 playoffs
assert.equal(Model.winterSeasonYear(new Date(2026, 9, 15)), 2026);  // Oct 2026 opening day

// 2. Schedule date range across month/year boundary & decisions hydration
const decRange = Model.scheduleRange(new Date(2026, 11, 30));
assert.equal(decRange.startDate, "2026-12-27");
assert.equal(decRange.endDate, "2027-01-05");
assert.ok(Model.scheduleUrl(new Date(2026, 11, 30)).includes("decisions"));

// 3. Markup neutralization & UI safety on untrusted API fields (tooltip/notification sinks)
const tracker = '<img src="https://example.invalid/tracker">Tigres\n\t<b>99</b>';
const safe = Model.sanitizeText(tracker, 60);
assert.ok(!safe.includes("<") && !safe.includes(">"), "Angle brackets must be neutralized");
assert.ok(!safe.includes("\n") && !safe.includes("\t"), "Control chars must be stripped");

const maliciousSchedulePayload = JSON.stringify({
  dates: [
    {
      date: "2026-12-10",
      games: [
        {
          gamePk: 900001,
          gameDate: "2026-12-10T23:30:00Z",
          officialDate: "2026-12-10",
          status: {
            abstractGameState: "Final",
            codedGameState: "D",
            detailedState: "Postponed",
            statusCode: "DI",
            reason: '<img src="https://example.invalid/rain">Lluvia'
          },
          venue: { name: "<script>alert(1)</script>Estadio Demo" },
          teams: {
            away: {
              team: { id: 9991, name: "<b>Visitante</b>", shortName: "<svg onload=x>Vis", abbreviation: "V<S" },
              leagueRecord: { wins: 10, losses: 5 }
            },
            home: {
              team: { id: 672, name: "Tigres del Licey", abbreviation: "LIC" },
              leagueRecord: { wins: 12, losses: 4 },
              probablePitcher: { fullName: '<a href="https://bad.invalid">Pitcher</a>' }
            }
          }
        }
      ]
    }
  ]
});

const parsedMalicious = Model.parseSchedule(maliciousSchedulePayload);
assert.equal(parsedMalicious.ok, true);
assert.equal(parsedMalicious.results.length, 1);
const pg = parsedMalicious.results[0];
assert.equal(pg.kind, "postponed", "Postponed game with abstractGameState=Final must NOT be classified as final");
assert.ok(!pg.reason.includes("<") && !pg.reason.includes(">"));
assert.ok(!pg.away.name.includes("<") && !pg.away.name.includes(">"));
assert.ok(!pg.away.shortName.includes("<") && !pg.away.shortName.includes(">"));
assert.ok(!pg.home.probablePitcher.includes("<") && !pg.home.probablePitcher.includes(">"));
assert.equal(pg.away.abbr, "VS");

// Live matchup + base occupancy + roster parsing (regression coverage)
const livePayload = JSON.stringify({
  dates: [{ date: "2026-12-10", games: [{
    gamePk: 1,
    gameDate: "2026-12-10T23:30:00Z",
    officialDate: "2026-12-10",
    status: { abstractGameState: "Live", codedGameState: "I", detailedState: "In Progress" },
    teams: { away: { team: { id: 669 }, score: 4 }, home: { team: { id: 671 }, score: 2 } },
    linescore: {
      currentInning: 7,
      inningState: "Top",
      balls: 3,
      strikes: 2,
      outs: 1,
      offense: {
        batter: { fullName: '<b>Juan Soto</b>' },
        onDeck: { fullName: "On Deck" },
        inHole: { fullName: "In Hole" },
        first: { id: 1 },
        second: { id: 2 },
        third: null
      },
      defense: { pitcher: { fullName: "Pedro Martinez" } },
      teams: { away: { hits: 7, errors: 0, leftOnBase: 5 }, home: { hits: 5, errors: 1, leftOnBase: 4 } },
      innings: [
        { num: 1, away: { runs: 2 }, home: { runs: 0 } },
        { num: 2, away: { runs: 0 }, home: { runs: 1 } }
      ]
    },
    decisions: {
      winner: { fullName: '<script>Win</script>' },
      loser: { fullName: "Lose Pitcher" },
      save: { fullName: "Save Closer" }
    }
  }] }]
});
const liveGame = Model.parseSchedule(livePayload).live[0];
const matchup = liveGame.linescore.matchup;
assert.equal(matchup.batter, "‹b›Juan Soto‹/b›", "Batter name must be sanitized");
assert.equal(matchup.pitcher, "Pedro Martinez");
assert.equal(matchup.bases.first, true);
assert.equal(matchup.bases.second, true);
assert.equal(matchup.bases.third, false);
assert.equal(Model.basesOccupied(matchup), 2);
assert.ok(!Model.shortPersonName(matchup.batter).includes("<"));
assert.equal(liveGame.linescore.innings.length, 2);
assert.equal(liveGame.linescore.innings[0].awayRuns, 2);
assert.equal(liveGame.linescore.awayLOB, 5);
assert.ok(!liveGame.decisions.winner.includes("<"), "Decision names must be sanitized");
assert.equal(liveGame.decisions.save, "Save Closer");

const rosterPayload = JSON.stringify({ roster: [
  { person: { id: 1, fullName: "Pitcher Uno" }, jerseyNumber: "42", position: { abbreviation: "P", type: "Pitcher" } },
  { person: { id: 2, fullName: "Player Dos" }, jerseyNumber: "7", position: { abbreviation: "OF", type: "Outfielder" } },
  { person: { id: 3, fullName: '<img src=x>Player Tres' }, jerseyNumber: "1", position: { abbreviation: "C", type: "Catcher" } }
] });
const roster = Model.parseRoster(rosterPayload);
assert.equal(roster.ok, true);
assert.equal(roster.pitchers.length, 1);
assert.equal(roster.hitters.length, 2);
assert.ok(!roster.hitters.some(h => h.name.includes("<")), "Roster names must be sanitized");
assert.equal(Model.teamIdForAbbr("LIC"), 672);
assert.ok(Model.rosterUrl(672, new Date(2026, 11, 10)).includes("/teams/672/roster"));

const tooltipSink = Model.sanitizeText(
  [
    "LIDOM",
    Model.formatGameCompact(pg, "2026-12-10", () => "7:30 PM", (k) => k),
    pg.reason
  ].join("\n"),
  640
);
assert.ok(!tooltipSink.includes("<") && !tooltipSink.includes(">"), "Tooltip sink must contain no markup");

// 4. Oversized payload rejection & malformed JSON safety
const oversized = "{" + " ".repeat(Model.MAX_PAYLOAD_BYTES + 10) + "}";
assert.equal(Model.parseSchedule(oversized).ok, false);
assert.equal(Model.parseStandings(oversized).ok, false);
assert.equal(Model.parseSchedule("not-json").ok, false);

// 5. Game classification, sorting with favorite team, and compact formatting
const sampleSchedule = JSON.stringify({
  dates: [
    {
      date: "2026-12-09",
      games: [
        {
          gamePk: 101,
          gameDate: "2026-12-09T23:00:00Z",
          officialDate: "2026-12-09",
          status: { abstractGameState: "Final", codedGameState: "F", detailedState: "Final" },
          teams: {
            away: { team: { id: 672 }, score: 7, isWinner: false },
            home: { team: { id: 670 }, score: 8, isWinner: true }
          },
          linescore: { currentInning: 9, inningState: "Top", outs: 3 }
        },
        {
          gamePk: 102,
          gameDate: "2026-12-09T23:30:00Z",
          officialDate: "2026-12-09",
          status: { abstractGameState: "Final", codedGameState: "F", detailedState: "Final" },
          teams: {
            away: { team: { id: 667 }, score: 5, isWinner: true },
            home: { team: { id: 668 }, score: 4, isWinner: false }
          },
          linescore: { currentInning: 11, inningState: "Bottom", outs: 3 }
        }
      ]
    },
    {
      date: "2026-12-10",
      games: [
        {
          gamePk: 201,
          gameDate: "2026-12-10T23:30:00Z",
          officialDate: "2026-12-10",
          status: { abstractGameState: "Live", codedGameState: "I", detailedState: "In Progress" },
          teams: {
            away: { team: { id: 669 }, score: 4 },
            home: { team: { id: 671 }, score: 2 }
          },
          linescore: { currentInning: 7, inningState: "Top", outs: 1 }
        }
      ]
    },
    {
      date: "2026-12-11",
      games: [
        {
          gamePk: 301,
          gameDate: "2026-12-11T23:30:00Z",
          officialDate: "2026-12-11",
          status: { abstractGameState: "Preview", codedGameState: "S", detailedState: "Scheduled" },
          teams: {
            away: { team: { id: 667 }, leagueRecord: { wins: 18, losses: 22 } },
            home: { team: { id: 672 }, leagueRecord: { wins: 22, losses: 18 } }
          }
        }
      ]
    }
  ]
});

const parsed = Model.parseSchedule(sampleSchedule);
assert.equal(parsed.live.length, 1);
assert.equal(parsed.results.length, 2);
assert.equal(parsed.upcoming.length, 1);

const sortedWithFav = Model.sortGamesForDisplay(parsed, "LIC");
assert.equal(sortedWithFav.results[0].gamePk, 101, "Favorite team LIC should sort first on same date");

const liveText = Model.formatGameCompact(sortedWithFav.live[0], "2026-12-10", () => "19:30");
assert.equal(liveText, "EST 4-2 ESC ▲7");

const extraInningsText = Model.formatGameCompact(
  parsed.results[1],
  "2026-12-10",
  () => "",
  (k) => (k === "status.finalInnings" ? "F/%1" : k)
);
assert.equal(extraInningsText, "AGU 5-4 TOR · F/11");

// 6. Standings parsing prefers postseason Round Robin when active
const roundRobinStandings = JSON.stringify({
  records: [
    {
      standingsType: "regularSeason",
      roundRobin: { status: "false" },
      teamRecords: [
        { team: { id: 667 }, wins: 32, losses: 17, winningPercentage: ".653", leagueGamesBack: "-", leagueRank: "1" }
      ]
    },
    {
      standingsType: "postseason",
      roundRobin: { status: "true", advance: 2 },
      teamRecords: [
        { team: { id: 671 }, wins: 10, losses: 5, winningPercentage: ".667", leagueGamesBack: "-", leagueRank: "1", streak: { streakType: "wins", streakNumber: 3 } },
        { team: { id: 669 }, wins: 8, losses: 7, winningPercentage: ".533", leagueGamesBack: "2.0", leagueRank: "2", streak: { streakType: "losses", streakNumber: 1 } }
      ]
    }
  ]
});
const st = Model.parseStandings(roundRobinStandings);
assert.equal(st.ok, true);
assert.equal(st.phase, "roundRobin");
assert.equal(st.qualifyCount, 2);
assert.equal(st.teams[0].abbr, "ESC");
assert.equal(st.teams[0].gb, "-");
assert.equal(st.teams[1].gb, "2.0");

// 6b. Date grouping & exclusion for Today vs Past/Future
const todayList = Model.gamesForDate(sortedWithFav, "2026-12-11");
assert.equal(todayList.length, 1);
assert.equal(todayList[0].gamePk, 301);
const pastGroups = Model.groupGamesByDate(sortedWithFav.results, "2026-12-09", 1);
assert.equal(pastGroups.length, 0);
const limitedGroups = Model.groupGamesByDate([
  { dateKey: "2026-12-09", gamePk: 1 },
  { dateKey: "2026-12-08", gamePk: 2 },
  { dateKey: "2026-12-07", gamePk: 3 }
], "2026-12-10", 2);
assert.equal(limitedGroups.length, 2);
assert.equal(limitedGroups[0].dateKey, "2026-12-09");
assert.equal(limitedGroups[1].dateKey, "2026-12-08");

// 7. Static checks across QML + i18n files
const enCatalog = JSON.parse(fs.readFileSync(path.join(pluginDir, "i18n/en.json"), "utf8"));
const esCatalog = JSON.parse(fs.readFileSync(path.join(pluginDir, "i18n/es.json"), "utf8"));
assert.deepEqual(Object.keys(enCatalog).sort(), Object.keys(esCatalog).sort(), "en.json and es.json keys must match");

const qmlFiles = fs.readdirSync(pluginDir).filter((f) => f.endsWith(".qml"));
for (const file of qmlFiles) {
  const src = fs.readFileSync(path.join(pluginDir, file), "utf8");
  assert.ok(!/Qt\.formatDate/.test(src), `${file} must not use Qt.formatDate`);
  assert.ok(!/Qt\.locale\(\s*\)/.test(src), `${file} must not use bare Qt.locale()`);
  assert.ok(!/^\s*(?:readonly\s+)?property\s+\w+\s+(state|visible|enabled|width|opacity|selected)\s*:/m.test(src), `${file} must not shadow built-in properties`);

  // Verify every Text {} block has textFormat: Text.PlainText
  const textBlocks = [...src.matchAll(/\bText\s*\{[^}]*\}/gs)];
  for (const m of textBlocks) {
    assert.ok(m[0].includes("textFormat: Text.PlainText"), `${file} has Text without Text.PlainText`);
  }

  // Verify all i18n keys referenced in QML exist in both catalogs
  const keyRefs = [...src.matchAll(/\.tn?\(\s*"([^"]+)"/g)];
  for (const m of keyRefs) {
    assert.ok(Object.prototype.hasOwnProperty.call(enCatalog, m[1]), `${file} references missing en.json key: ${m[1]}`);
    assert.ok(Object.prototype.hasOwnProperty.call(esCatalog, m[1]), `${file} references missing es.json key: ${m[1]}`);
  }
}

console.log("All OmaLidom unit, safety, i18n, and QML checks passed.");
