import QtQuick
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "LidomModel.js" as Model

BarWidget {
  id: root
  moduleName: "OmaLidom"

  Commons.Translations {
    id: i18nStrings
    directory: Qt.resolvedUrl("i18n")
  }

  // Test/preview override hook so `omarchy agent look plugin --set previewLive=true`
  // can inspect the live-game urgent icon state without hitting the network.
  property bool previewLive: false

  property bool popupOpen: false
  readonly property bool opened: popupOpen
  property string activeTab: "games"
  property int expandedGamePk: 0

  property var scheduleData: ({ ok: false, live: [], upcoming: [], results: [], allGames: [] })
  property var standingsData: ({ ok: false, phase: "regular", qualifyCount: 4, teams: [] })
  property bool loadingSchedule: false
  property bool loadingStandings: false
  property bool scheduleError: false
  property bool standingsError: false
  property double lastUpdatedMs: 0
  property string localAutoRefreshOverride: ""
  property string localFavoriteOverride: "__unset__"

  property string rosterTeam: ""
  property string activeRosterTeam: ""
  property var rosterData: ({ ok: false, teamId: 0, pitchers: [], hitters: [] })
  property bool loadingRoster: false
  property bool rosterError: false

  readonly property bool isFetching: loadingSchedule || loadingStandings || loadingRoster
  readonly property bool hasError: scheduleError && !scheduleData.ok
  readonly property string favoriteTeam: localFavoriteOverride !== "__unset__"
    ? Model.sanitizeAbbr(localFavoriteOverride)
    : Model.sanitizeAbbr(setting("favoriteTeam", ""))
  readonly property int refreshMinutes: Math.max(1, Math.min(60, parseInt(setting("refreshMinutes", 5), 10) || 5))
  readonly property bool autoRefreshEnabled: localAutoRefreshOverride !== ""
    ? (localAutoRefreshOverride === "true")
    : (setting("autoRefresh", true) !== false)

  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property string todayKey: Model.localDateKey(new Date())
  readonly property string tomorrowKey: Model.shiftDateKey(new Date(), 1)
  readonly property string yesterdayKey: Model.shiftDateKey(new Date(), -1)

  readonly property var sortedGames: Model.sortGamesForDisplay(scheduleData, favoriteTeam)
  readonly property bool hasLiveGame: previewLive || (sortedGames.live.length > 0)

  readonly property var todayGames: Model.gamesForDate(sortedGames, todayKey)
  readonly property var upcomingGroups: Model.groupGamesByDate(sortedGames.upcoming, todayKey, 3)
  readonly property var resultGroups: Model.groupGamesByDate(sortedGames.results, todayKey, 1)

  readonly property string phaseLabel: {
    var phase = standingsData && standingsData.phase ? standingsData.phase : "regular"
    if (phase === "roundRobin") return i18nStrings.t("phase.roundRobin")
    if (phase === "final") return i18nStrings.t("phase.final")
    if (scheduleData.ok && sortedGames.live.length === 0 && sortedGames.upcoming.length === 0 && sortedGames.results.length === 0) {
      return i18nStrings.t("phase.offseason")
    }
    return i18nStrings.t("phase.regular")
  }

  function open() {
    popupOpen = true
    if (!scheduleData.ok || (Date.now() - lastUpdatedMs) > 60000) refresh()
  }

  function close() {
    popupOpen = false
  }

  function toggle() {
    if (popupOpen) close()
    else open()
  }

  function formatShortTime(ms) {
    if (!ms || ms <= 0) return ""
    return new Date(ms).toLocaleTimeString(formatLocale, Locale.ShortFormat)
  }

  function formatShortWeekday(dateKey) {
    var d = Model.parseIsoDateKey(dateKey)
    if (!d) return ""
    return formatLocale.standaloneDayName(d.getDay(), Locale.ShortFormat)
  }

  function formatGroupDate(dateKey) {
    if (dateKey === todayKey) return i18nStrings.t("date.today")
    if (dateKey === tomorrowKey) return i18nStrings.t("date.tomorrow")
    if (dateKey === yesterdayKey) return i18nStrings.t("date.yesterday")
    var d = Model.parseIsoDateKey(dateKey)
    if (!d) return Model.sanitizeText(dateKey, 16)
    var dayName = formatLocale.standaloneDayName(d.getDay(), Locale.ShortFormat)
    var dayNum = Commons.I18n.formatNumber(d.getDate())
    var monthName = formatLocale.standaloneMonthName(d.getMonth(), Locale.ShortFormat)
    return dayName + " " + dayNum + " " + monthName
  }

  function formatCompactLine(game) {
    return Model.formatGameCompact(
      game,
      todayKey,
      function(ms) { return formatShortTime(ms) },
      function(k) { return i18nStrings.t(k) },
      function(key) { return formatShortWeekday(key) },
      function(v) { return Commons.I18n.formatNumber(v) }
    )
  }

  function persistSetting(key, value) {
    var entry = { id: root.moduleName }
    if (root.settings && typeof root.settings === "object") {
      for (var k in root.settings) {
        if (k !== "id") entry[k] = root.settings[k]
      }
    }
    entry[key] = value
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
  }

  function toggleFavoriteTeam(abbr) {
    var clean = Model.sanitizeAbbr(abbr)
    var next = (clean === favoriteTeam) ? "" : clean
    localFavoriteOverride = next
    persistSetting("favoriteTeam", next)
  }

  function toggleAutoRefresh() {
    var next = !autoRefreshEnabled
    localAutoRefreshOverride = next ? "true" : "false"
    persistSetting("autoRefresh", next)
  }

  function sendNotificationSummary() {
    var lines = []
    var featured = sortedGames.live[0] || todayGames[0] || sortedGames.results[0] || sortedGames.upcoming[0] || null
    if (featured) lines.push(formatCompactLine(featured))
    if (featured && featured.kind === "live" && featured.linescore && featured.linescore.matchup) {
      var m = featured.linescore.matchup
      var det = []
      if (m.pitcher) det.push(i18nStrings.t("live.pitching") + " " + Model.shortPersonName(m.pitcher))
      if (m.batter) det.push(i18nStrings.t("live.batting") + " " + Model.shortPersonName(m.batter))
      if (m.balls !== null && m.strikes !== null) det.push(m.balls + "-" + m.strikes)
      if (det.length > 0) lines.push(det.join(" · "))
    }
    if (featured && featured.kind === "upcoming") {
      var probables = Model.probablePitchersText(featured)
      if (probables) lines.push(i18nStrings.t("upcoming.probable") + " " + probables)
    }
    if (sortedGames.upcoming.length > 0 && (!featured || featured.kind !== "upcoming")) {
      lines.push(i18nStrings.t("tooltip.upcoming") + ": " + formatCompactLine(sortedGames.upcoming[0]))
    }
    if (lines.length === 0) lines.push(i18nStrings.t("state.emptyGames"))
    var safeTitle = Model.sanitizeText(i18nStrings.t("notify.title"), 48)
    var safeBody = Model.sanitizeText(lines.join(" · "), 200)
    Util.execArgv(["omarchy-notification-send", safeTitle, safeBody])
  }

  function refresh() {
    var now = new Date()
    if (!scheduleProc.running) {
      loadingSchedule = true
      scheduleProc.command = [
        "curl", "-fsS", "--max-time", "10", "--max-filesize", String(Model.MAX_PAYLOAD_BYTES),
        Model.scheduleUrl(now)
      ]
      scheduleProc.running = true
    }
    if (!standingsProc.running) {
      loadingStandings = true
      standingsProc.command = [
        "curl", "-fsS", "--max-time", "10", "--max-filesize", String(Model.MAX_PAYLOAD_BYTES),
        Model.standingsUrl(now)
      ]
      standingsProc.running = true
    }
    if (activeTab === "roster") refreshRoster()
  }

  function refreshRoster() {
    var team = rosterTeam !== "" ? rosterTeam : (favoriteTeam !== "" ? favoriteTeam : "")
    if (team === "") return
    var teamId = Model.teamIdForAbbr(team)
    if (teamId <= 0) return
    if (rosterProc.running) return
    activeRosterTeam = team
    loadingRoster = true
    rosterError = false
    var now = new Date()
    rosterProc.command = [
      "curl", "-fsS", "--max-time", "10", "--max-filesize", String(Model.MAX_PAYLOAD_BYTES),
      Model.rosterUrl(teamId, now)
    ]
    rosterProc.running = true
  }

  function ensureRosterTeam() {
    if (rosterTeam !== "") return
    if (favoriteTeam !== "") { rosterTeam = favoriteTeam; return }
    // pick first team from standings or default
    if (standingsData.ok && standingsData.teams.length > 0) { rosterTeam = standingsData.teams[0].abbr; return }
    rosterTeam = "AGU"
  }

  Process {
    id: scheduleProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.loadingSchedule = false
        var parsed = Model.parseSchedule(text)
        if (parsed.ok) {
          root.scheduleData = parsed
          root.scheduleError = false
          root.lastUpdatedMs = Date.now()
        } else {
          root.scheduleError = true
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.loadingSchedule = false
        root.scheduleError = true
      }
    }
  }

  Process {
    id: standingsProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.loadingStandings = false
        var parsed = Model.parseStandings(text)
        if (parsed.ok) {
          root.standingsData = parsed
          root.standingsError = false
          root.lastUpdatedMs = Date.now()
        } else {
          root.standingsError = true
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.loadingStandings = false
        root.standingsError = true
      }
    }
  }

  Process {
    id: rosterProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.loadingRoster = false
        var currentTeam = root.rosterTeam !== "" ? root.rosterTeam : root.favoriteTeam
        if (currentTeam !== "" && currentTeam !== root.activeRosterTeam) {
          root.refreshRoster()
          return
        }
        var parsed = Model.parseRoster(text)
        if (parsed.ok) {
          root.rosterData = parsed
          root.rosterError = false
        } else {
          root.rosterError = true
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.loadingRoster = false
        var currentTeam = root.rosterTeam !== "" ? root.rosterTeam : root.favoriteTeam
        if (currentTeam !== "" && currentTeam !== root.activeRosterTeam) {
          root.refreshRoster()
          return
        }
        root.rosterError = true
      }
    }
  }

  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: if (online && autoRefreshEnabled) refresh()

  Timer {
    id: refreshTimer
    interval: root.hasLiveGame ? 60000 : root.refreshMinutes * 60 * 1000
    running: root.autoRefreshEnabled
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Component.onCompleted: {
    if (!root.autoRefreshEnabled && !scheduleData.ok) {
      refresh()
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰡒"
    active: root.hasLiveGame
    tooltipText: {
      var base = i18nStrings.t("title")
      if (root.hasLiveGame && sortedGames.live[0] && sortedGames.live[0].linescore && sortedGames.live[0].linescore.matchup) {
        var m = sortedGames.live[0].linescore.matchup
        var bits = []
        if (m.pitcher) bits.push(i18nStrings.t("live.pitching") + " " + Model.shortPersonName(m.pitcher))
        if (m.batter) bits.push(i18nStrings.t("live.batting") + " " + Model.shortPersonName(m.batter))
        if (m.bases && Model.basesOccupied(m) > 0) bits.push(i18nStrings.t("live.bases") + " " + Commons.I18n.formatNumber(Model.basesOccupied(m)))
        if (bits.length > 0) base += " · " + bits.join(" · ")
      } else if (!root.hasLiveGame && sortedGames.upcoming.length > 0) {
        var next = sortedGames.upcoming[0]
        var probables = Model.probablePitchersText(next)
        base += " · " + i18nStrings.t("tooltip.upcoming") + ": "
          + next.away.abbr + "@" + next.home.abbr
          + (probables ? (" · " + probables) : "")
      }
      return Model.sanitizeText(base, 140)
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.refresh()
      else if (mouseButton === Qt.MiddleButton) root.sendNotificationSummary()
      else root.toggle()
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen

    readonly property color textColor: Commons.Color.popups.text
    readonly property color mutedColor: Util.alpha(textColor, 0.62)
    readonly property real maxBodyHeight: Math.max(
      Style.space(160),
      (popup.availableCardHeight > 0 ? popup.availableCardHeight : Style.space(560))
        - popup.verticalContentInset
        - headerRow.implicitHeight
        - tabBar.implicitHeight
        - footerRow.implicitHeight
        - Style.space(48)
    )
    readonly property real naturalBodyHeight: root.activeTab === "standings"
      ? standingsView.implicitHeight
      : (root.activeTab === "roster" ? rosterView.implicitHeight : gamesColumn.implicitHeight)
    readonly property real bodyHeight: Math.min(Math.max(Style.space(80), naturalBodyHeight), Math.min(Style.space(390), maxBodyHeight))

    contentWidth: popup.fittedContentWidth(Style.space(388))
    contentHeight: popup.fittedContentHeight(
      headerRow.implicitHeight + tabBar.implicitHeight + bodyHeight + footerRow.implicitHeight + Style.space(40)
    )

    Column {
      id: popupColumn
      width: parent.width
      spacing: Style.space(10)

      // Header
      Item {
        id: headerRow
        width: parent.width
        implicitHeight: Math.max(titleGroup.implicitHeight, headerActions.implicitHeight)

        Row {
          id: titleGroup
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          PlainText {
            text: "󰡒"
            color: root.hasLiveGame ? Commons.Color.urgent : Commons.Color.accent
            font.pixelSize: Style.font.heading
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            spacing: Style.space(1)
            anchors.verticalCenter: parent.verticalCenter

            Row {
              spacing: Style.space(6)
              PlainText {
                text: i18nStrings.t("title")
                color: popup.textColor
                font.pixelSize: Style.font.subtitle
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
              PlainText {
                visible: root.hasLiveGame
                text: "󰐾 " + i18nStrings.tn("bar.liveCount", root.sortedGames.live.length).replace("%1", Commons.I18n.formatNumber(root.sortedGames.live.length))
                color: Commons.Color.urgent
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            PlainText {
              text: root.phaseLabel
              color: popup.mutedColor
              font.pixelSize: Style.font.caption
            }
          }
        }

        Row {
          id: headerActions
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)

          PanelActionButton {
            iconText: root.autoRefreshEnabled ? "󰃰" : "󰅐"
            foreground: root.autoRefreshEnabled ? Commons.Color.accent : popup.mutedColor
            tooltipText: root.autoRefreshEnabled
              ? i18nStrings.t("action.autoRefreshOn")
              : i18nStrings.t("action.autoRefreshOff")
            onClicked: root.toggleAutoRefresh()
          }

          Button {
            iconText: "󰑐"
            iconSize: Style.font.body
            iconSpinning: root.isFetching
            foreground: popup.textColor
            horizontalPadding: Style.space(6)
            verticalPadding: Style.space(4)
            tooltipText: i18nStrings.t("action.refresh")
            onClicked: root.refresh()
          }
        }
      }

      // Tabs
      ButtonGroup {
        id: tabBar
        width: parent.width
        foreground: popup.textColor
        accent: Commons.Color.accent
        value: root.activeTab
        options: [
          { value: "games", label: i18nStrings.t("tabs.games") },
          { value: "standings", label: i18nStrings.t("tabs.standings") },
          { value: "roster", label: i18nStrings.t("tabs.roster") }
        ]
        onChanged: function(val) {
          root.activeTab = val
          bodyFlick.contentY = 0
          if (val === "roster") {
            root.ensureRosterTeam()
            root.refreshRoster()
          }
        }
      }

      PanelSeparator {
        foreground: popup.textColor
      }

      // Scrollable body
      Flickable {
        id: bodyFlick
        width: parent.width
        height: popup.bodyHeight
        contentWidth: width
        contentHeight: root.activeTab === "standings"
          ? standingsView.implicitHeight
          : (root.activeTab === "roster" ? rosterView.implicitHeight : gamesColumn.implicitHeight)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        WheelScroll {
          flickable: bodyFlick
        }

        Column {
          id: gamesColumn
          visible: root.activeTab === "games"
          width: bodyFlick.width
          spacing: Style.space(10)

          PlainText {
            visible: root.hasError
            width: parent.width
            text: i18nStrings.t("state.error")
            color: Commons.Color.urgent
            font.pixelSize: Style.font.bodySmall
          }

          PlainText {
            visible: root.isFetching && !root.scheduleData.ok
            width: parent.width
            text: i18nStrings.t("state.loading")
            color: popup.mutedColor
            font.pixelSize: Style.font.bodySmall
            font.italic: true
          }

          PlainText {
            visible: !root.isFetching && root.scheduleData.ok
              && root.sortedGames.live.length === 0
              && root.sortedGames.upcoming.length === 0
              && root.sortedGames.results.length === 0
            width: parent.width
            text: i18nStrings.t("state.emptyGames")
            color: popup.mutedColor
            font.pixelSize: Style.font.bodySmall
            font.italic: true
          }

          // When no game is live, show upcoming probable starters (if any) and link to roster tab
          Column {
            visible: !root.isFetching && root.scheduleData.ok
              && root.sortedGames.live.length === 0
              && (root.sortedGames.upcoming.length > 0 || root.sortedGames.results.length === 0)
            width: parent.width
            spacing: Style.space(4)

            PanelSectionHeader {
              visible: root.sortedGames.upcoming.length > 0
              text: i18nStrings.t("starters.title")
              foreground: popup.textColor
            }

            PlainText {
              width: parent.width
              text: i18nStrings.t("starters.hint")
              color: popup.mutedColor
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            Repeater {
              model: root.sortedGames.upcoming.slice(0, 3)
              delegate: PlainText {
                required property var modelData
                width: parent.width
                text: {
                  var p = Model.probablePitchersText(modelData)
                  return modelData.away.abbr + "@" + modelData.home.abbr + (p ? (" · " + p) : " · " + i18nStrings.t("status.tbd"))
                }
                color: popup.textColor
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }
          }

          // Live games
          Column {
            visible: root.sortedGames.live.length > 0
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: i18nStrings.t("section.live")
              foreground: Commons.Color.urgent
            }

            Repeater {
              model: root.sortedGames.live
              delegate: GameRow {
                required property var modelData
                game: modelData
                strings: i18nStrings
                formatLocale: root.formatLocale
                favoriteTeam: root.favoriteTeam
                textColor: popup.textColor
                expanded: root.expandedGamePk === modelData.gamePk
                onToggled: root.expandedGamePk = (root.expandedGamePk === modelData.gamePk ? 0 : modelData.gamePk)
              }
            }
          }

          // Today's games (upcoming & finished today)
          Column {
            visible: root.todayGames.length > 0
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: i18nStrings.t("date.today").toUpperCase()
              foreground: popup.textColor
            }

            Repeater {
              model: root.todayGames
              delegate: GameRow {
                required property var modelData
                game: modelData
                strings: i18nStrings
                formatLocale: root.formatLocale
                favoriteTeam: root.favoriteTeam
                textColor: popup.textColor
                expanded: root.expandedGamePk === modelData.gamePk
                onToggled: root.expandedGamePk = (root.expandedGamePk === modelData.gamePk ? 0 : modelData.gamePk)
              }
            }
          }

          // Recent results and upcoming games grouped by date
          Repeater {
            model: [
              { title: i18nStrings.t("section.results"), groups: root.resultGroups },
              { title: i18nStrings.t("section.upcoming"), groups: root.upcomingGroups }
            ]

            Column {
              required property var modelData
              visible: modelData.groups.length > 0
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                text: modelData.title
                foreground: popup.textColor
              }

              Repeater {
                model: modelData.groups

                Column {
                  required property var modelData
                  width: parent.width
                  spacing: Style.space(5)

                  PlainText {
                    text: root.formatGroupDate(modelData.dateKey)
                    color: popup.mutedColor
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  Repeater {
                    model: modelData.games
                    delegate: GameRow {
                      required property var modelData
                      game: modelData
                      strings: i18nStrings
                      formatLocale: root.formatLocale
                      favoriteTeam: root.favoriteTeam
                      textColor: popup.textColor
                      expanded: root.expandedGamePk === modelData.gamePk
                      onToggled: root.expandedGamePk = (root.expandedGamePk === modelData.gamePk ? 0 : modelData.gamePk)
                    }
                  }
                }
              }
            }
          }
        }

        StandingsView {
          id: standingsView
          visible: root.activeTab === "standings"
          width: bodyFlick.width
          standings: root.standingsData
          strings: i18nStrings
          favoriteTeam: root.favoriteTeam
          textColor: popup.textColor
          onToggleFavorite: function(abbr) { root.toggleFavoriteTeam(abbr) }
        }

        Column {
          id: rosterView
          visible: root.activeTab === "roster"
          width: bodyFlick.width
          spacing: Style.space(8)

          Row {
            width: parent.width
            spacing: Style.space(6)

            PlainText {
              text: i18nStrings.t("roster.pickTeam")
              color: popup.mutedColor
              font.pixelSize: Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          Flow {
            width: parent.width
            spacing: Style.space(4)

            Repeater {
              model: ["AGU", "ESC", "EST", "GIG", "LIC", "TOR"]
              delegate: Button {
                required property var modelData
                text: modelData
                selected: root.rosterTeam === modelData
                foreground: root.rosterTeam === modelData ? Commons.Color.accent : popup.textColor
                horizontalPadding: Style.space(8)
                verticalPadding: Style.space(3)
                onClicked: {
                  root.rosterTeam = modelData
                  root.refreshRoster()
                }
              }
            }
          }

          PlainText {
            visible: root.loadingRoster
            width: parent.width
            text: i18nStrings.t("roster.loading")
            color: popup.mutedColor
            font.pixelSize: Style.font.bodySmall
            font.italic: true
          }

          PlainText {
            visible: root.rosterError && !root.rosterData.ok
            width: parent.width
            text: i18nStrings.t("roster.error")
            color: Commons.Color.urgent
            font.pixelSize: Style.font.bodySmall
          }

          PlainText {
            visible: !root.loadingRoster && root.rosterData.ok && root.rosterData.pitchers.length === 0 && root.rosterData.hitters.length === 0
            width: parent.width
            text: i18nStrings.t("roster.empty")
            color: popup.mutedColor
            font.pixelSize: Style.font.bodySmall
            font.italic: true
          }

          Column {
            visible: root.rosterData.ok && root.rosterData.pitchers.length > 0
            width: parent.width
            spacing: Style.space(4)

            PanelSectionHeader {
              text: i18nStrings.t("roster.pitchers")
              foreground: popup.textColor
            }

            Repeater {
              model: root.rosterData.pitchers
              delegate: Row {
                required property var modelData
                width: parent.width
                spacing: Style.space(6)

                PlainText {
                  width: Style.space(28)
                  horizontalAlignment: Text.AlignRight
                  text: modelData.jersey !== "" ? Commons.I18n.formatNumber(parseInt(modelData.jersey, 10) || 0) : ""
                  color: popup.mutedColor
                  font.pixelSize: Style.font.caption
                }
                PlainText {
                  width: Style.space(30)
                  text: modelData.position
                  color: popup.mutedColor
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
                PlainText {
                  width: Math.max(0, parent.width - Style.space(74))
                  text: modelData.name
                  color: popup.textColor
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }
              }
            }
          }

          Column {
            visible: root.rosterData.ok && root.rosterData.hitters.length > 0
            width: parent.width
            spacing: Style.space(4)

            PanelSectionHeader {
              text: i18nStrings.t("roster.hitters")
              foreground: popup.textColor
            }

            Repeater {
              model: root.rosterData.hitters
              delegate: Row {
                required property var modelData
                width: parent.width
                spacing: Style.space(6)

                PlainText {
                  width: Style.space(28)
                  horizontalAlignment: Text.AlignRight
                  text: modelData.jersey !== "" ? Commons.I18n.formatNumber(parseInt(modelData.jersey, 10) || 0) : ""
                  color: popup.mutedColor
                  font.pixelSize: Style.font.caption
                }
                PlainText {
                  width: Style.space(30)
                  text: modelData.position
                  color: popup.mutedColor
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
                PlainText {
                  width: Math.max(0, parent.width - Style.space(74))
                  text: modelData.name
                  color: popup.textColor
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }
              }
            }
          }
        }
      }

      PanelSeparator {
        foreground: popup.textColor
      }

      // Footer
      Item {
        id: footerRow
        width: parent.width
        implicitHeight: Math.max(footerLeft.implicitHeight, footerRight.implicitHeight)

        PlainText {
          id: footerLeft
          anchors.left: parent.left
          anchors.right: footerRight.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: root.favoriteTeam !== ""
            ? i18nStrings.t("footer.favorite").replace("%1", root.favoriteTeam)
            : i18nStrings.t("footer.pinHint")
          color: popup.mutedColor
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }

        PlainText {
          id: footerRight
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: root.lastUpdatedMs > 0
            ? i18nStrings.t("footer.updated").replace("%1", root.formatShortTime(root.lastUpdatedMs))
            : ""
          color: popup.mutedColor
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
