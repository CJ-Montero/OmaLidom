import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BorderSurface {
  id: root

  required property var game
  required property var strings
  required property var formatLocale
  property string favoriteTeam: ""
  property bool expanded: false
  property color textColor: Commons.Color.popups.text
  property color mutedColor: Util.alpha(textColor, 0.62)
  property color accentColor: Commons.Color.accent
  property color urgentColor: Commons.Color.urgent

  signal toggled()

  readonly property bool isLive: !!game && game.kind === "live"
  readonly property bool isFinal: !!game && game.kind === "final"
  readonly property bool isPostponed: !!game && game.kind === "postponed"
  readonly property bool isUpcoming: !!game && game.kind === "upcoming"
  readonly property bool involvesFavorite: !!game && favoriteTeam !== ""
    && (game.away.abbr === favoriteTeam || game.home.abbr === favoriteTeam)

  readonly property string statusPrimaryText: {
    if (!game) return ""
    if (isLive) {
      var ls = game.linescore || {}
      var st = String(ls.inningState || "").toLowerCase()
      var inn = ls.inning ? Commons.I18n.formatNumber(ls.inning) : ""
      if (!inn) return strings.t("bar.liveCount").replace("%1", "").trim()
      if (st === "top") return strings.t("inning.top").replace("%1", inn)
      if (st === "bottom") return strings.t("inning.bottom").replace("%1", inn)
      if (st === "middle") return strings.t("inning.middle").replace("%1", inn)
      if (st === "end") return strings.t("inning.end").replace("%1", inn)
      return inn
    }
    if (isFinal) {
      var innings = game.linescore && game.linescore.inning ? game.linescore.inning : 9
      if (innings !== 9) return strings.t("status.finalInnings").replace("%1", Commons.I18n.formatNumber(innings))
      return strings.t("status.final")
    }
    if (isPostponed) return strings.t(game.detailKey || "status.postponed")
    if (game.startTimeTBD) return strings.t("status.tbd")
    if (game.gameDateMs > 0) {
      return new Date(game.gameDateMs).toLocaleTimeString(formatLocale, Locale.ShortFormat)
    }
    return ""
  }

  readonly property string statusSecondaryText: {
    if (!game) return ""
    if (isLive && game.linescore && game.linescore.outs !== null && game.linescore.outs !== undefined) {
      var outs = game.linescore.outs
      return strings.tn("inning.outs", outs).replace("%1", Commons.I18n.formatNumber(outs))
    }
    if (isPostponed && game.reason) return game.reason
    if (game.doubleHeader) return "G" + Commons.I18n.formatNumber(game.gameNumber || 1)
    return ""
  }

  readonly property var matchup: (game && game.linescore && game.linescore.matchup) ? game.linescore.matchup : null
  readonly property bool hasMatchup: isLive && !!matchup && (matchup.batter !== "" || matchup.pitcher !== "")

  function shortName(name) {
    var clean = String(name || "").trim()
    if (clean === "") return ""
    var parts = clean.split(/\s+/).filter(function(p) { return p.length > 0 })
    if (parts.length <= 2) return clean
    return parts[0].charAt(0) + ". " + parts.slice(1).join(" ")
  }

  function basesText() {
    if (!matchup || !matchup.bases) return ""
    var b = matchup.bases
    var occupied = []
    if (b.first) occupied.push("1B")
    if (b.second) occupied.push("2B")
    if (b.third) occupied.push("3B")
    return occupied.join(", ") || "-"
  }

  readonly property string matchupText: {
    if (!hasMatchup) return ""
    var parts = []
    if (matchup.pitcher !== "") parts.push(strings.t("live.pitching") + " " + shortName(matchup.pitcher))
    if (matchup.batter !== "") parts.push(strings.t("live.batting") + " " + shortName(matchup.batter))
    parts.push(strings.t("live.bases") + " " + basesText())
    if (matchup.balls !== null && matchup.strikes !== null) {
      parts.push(Commons.I18n.formatNumber(matchup.balls) + "-" + Commons.I18n.formatNumber(matchup.strikes))
    }
    return parts.join(" · ")
  }

  readonly property string subtitleText: {
    if (!game) return ""
    var parts = []
    if (game.venue) parts.push(game.venue)
    if (isUpcoming) {
      var awayP = game.away && game.away.probablePitcher ? game.away.probablePitcher : ""
      var homeP = game.home && game.home.probablePitcher ? game.home.probablePitcher : ""
      if (awayP && homeP) parts.push(strings.t("upcoming.probable") + " " + awayP + " vs " + homeP)
      else if (awayP || homeP) parts.push(strings.t("upcoming.probable") + " " + (awayP || homeP))
      else parts.push(strings.t("upcoming.probable") + " " + strings.t("status.tbd"))
    }
    return parts.join(" · ")
  }

  readonly property var rawInnings: (game && game.linescore && game.linescore.innings && typeof game.linescore.innings.length === "number")
    ? game.linescore.innings
    : []
  readonly property var boxInnings: {
    if (!isLive && !isFinal) return []
    var byNum = {}
    var maxNum = 9
    for (var i = 0; i < rawInnings.length; i++) {
      var item = rawInnings[i]
      if (!item || !item.num) continue
      byNum[item.num] = item
      if (item.num > maxNum) maxNum = item.num
    }
    var startNum = maxNum > 10 ? (maxNum - 9) : 1
    var out = []
    for (var n = startNum; n <= maxNum; n++) {
      var entry = byNum[n] || null
      out.push({
        num: n,
        awayRuns: entry ? entry.awayRuns : null,
        homeRuns: entry ? entry.homeRuns : null
      })
    }
    return out
  }
  readonly property bool hasBoxScore: (isLive || isFinal) && !!game && !!game.linescore
    && (rawInnings.length > 0 || game.linescore.awayHits !== null || game.linescore.homeHits !== null)
  readonly property string decisionsText: {
    if (!isFinal || !game || !game.decisions) return ""
    var d = game.decisions
    var parts = []
    if (d.winner) parts.push(strings.t("final.win") + " " + d.winner)
    if (d.loser) parts.push(strings.t("final.loss") + " " + d.loser)
    if (d.save) parts.push(strings.t("final.save") + " " + d.save)
    return parts.join(" · ")
  }
  readonly property string liveDetailText: {
    if (!hasMatchup) return ""
    var parts = []
    if (matchup.pitcher !== "") parts.push(strings.t("live.pitching") + " " + matchup.pitcher)
    if (matchup.batter !== "") parts.push(strings.t("live.batting") + " " + matchup.batter)
    if (matchup.onDeck !== "") parts.push(strings.t("live.onDeck") + " " + matchup.onDeck)
    return parts.join(" · ")
  }
  readonly property string recordSummaryText: {
    if (!game) return ""
    var bits = []
    if (game.away && game.away.recordText) bits.push(game.away.shortName + " " + game.away.recordText)
    if (game.home && game.home.recordText) bits.push(game.home.shortName + " " + game.home.recordText)
    if (bits.length === 0) return ""
    return strings.t("detail.record") + " " + bits.join(" · ")
  }
  readonly property bool hasExpandedDetails: hasBoxScore || liveDetailText !== "" || decisionsText !== "" || recordSummaryText !== ""

  width: parent ? parent.width : Style.space(340)
  implicitHeight: contentCol.implicitHeight + Style.space(10)
  radius: Style.spacing.labelGap
  color: isLive
    ? Util.alpha(urgentColor, rowMouse.containsMouse || expanded ? 0.18 : 0.12)
    : (involvesFavorite
      ? Style.selectedFillFor(textColor, accentColor)
      : (rowMouse.containsMouse || expanded ? Style.hoverFillFor(textColor, accentColor) : Style.normalFillFor(textColor, accentColor)))
  borderSpec: isLive
    ? Border.controlSpec("normal", urgentColor, urgentColor)
    : (involvesFavorite
      ? Border.controlSpec("normal", textColor, accentColor)
      : Border.controlSpec("normal", Util.alpha(textColor, rowMouse.containsMouse || expanded ? 0.55 : 0.35), accentColor))

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.toggled()
  }

  Column {
    id: contentCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: root.borderLeft + Style.space(10)
    anchors.rightMargin: root.borderRight + Style.space(10)
    spacing: Style.space(5)

    Item {
      width: parent.width
      height: Math.max(teamsCol.implicitHeight, statusCol.implicitHeight)

      Column {
        id: teamsCol
        anchors.left: parent.left
        anchors.right: statusCol.left
        anchors.rightMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(3)

        // Away team
        Item {
          width: parent.width
          height: awayName.implicitHeight

          Row {
            anchors.left: parent.left
            anchors.right: awayRight.left
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(5)

            PlainText {
              id: awayFavStar
              visible: root.favoriteTeam !== "" && !!root.game && root.game.away.abbr === root.favoriteTeam
              text: "󰓎"
              color: root.accentColor
              font.pixelSize: Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }

            PlainText {
              id: awayName
              text: root.game ? root.game.away.shortName : ""
              color: root.isFinal && root.game && !root.game.away.isWinner ? root.mutedColor : root.textColor
              font.pixelSize: Style.font.body
              font.bold: (root.isFinal || root.isLive) && !!root.game && root.game.away.isWinner
              elide: Text.ElideRight
              width: Math.max(0, parent.width - (awayFavStar.visible ? awayFavStar.implicitWidth + Style.space(5) : 0))
            }
          }

          PlainText {
            id: awayRight
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: {
              if (!root.game) return ""
              if ((root.isFinal || root.isLive) && root.game.away.score !== null) {
                return Commons.I18n.formatNumber(root.game.away.score)
              }
              return root.game.away.recordText || ""
            }
            color: (root.isFinal || root.isLive)
              ? (root.isFinal && root.game && !root.game.away.isWinner ? root.mutedColor : root.textColor)
              : root.mutedColor
            font.pixelSize: (root.isFinal || root.isLive) ? Style.font.body : Style.font.caption
            font.bold: (root.isFinal || root.isLive) && !!root.game && root.game.away.isWinner
          }
        }

        // Home team
        Item {
          width: parent.width
          height: homeName.implicitHeight

          Row {
            anchors.left: parent.left
            anchors.right: homeRight.left
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(5)

            PlainText {
              id: homeFavStar
              visible: root.favoriteTeam !== "" && !!root.game && root.game.home.abbr === root.favoriteTeam
              text: "󰓎"
              color: root.accentColor
              font.pixelSize: Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }

            PlainText {
              id: homeName
              text: root.game ? root.game.home.shortName : ""
              color: root.isFinal && root.game && !root.game.home.isWinner ? root.mutedColor : root.textColor
              font.pixelSize: Style.font.body
              font.bold: (root.isFinal || root.isLive) && !!root.game && root.game.home.isWinner
              elide: Text.ElideRight
              width: Math.max(0, parent.width - (homeFavStar.visible ? homeFavStar.implicitWidth + Style.space(5) : 0))
            }
          }

          PlainText {
            id: homeRight
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: {
              if (!root.game) return ""
              if ((root.isFinal || root.isLive) && root.game.home.score !== null) {
                return Commons.I18n.formatNumber(root.game.home.score)
              }
              return root.game.home.recordText || ""
            }
            color: (root.isFinal || root.isLive)
              ? (root.isFinal && root.game && !root.game.home.isWinner ? root.mutedColor : root.textColor)
              : root.mutedColor
            font.pixelSize: (root.isFinal || root.isLive) ? Style.font.body : Style.font.caption
            font.bold: (root.isFinal || root.isLive) && !!root.game && root.game.home.isWinner
          }
        }
      }

      Column {
        id: statusCol
        width: Style.space(86)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        PlainText {
          width: parent.width
          horizontalAlignment: Text.AlignRight
          text: root.statusPrimaryText
          color: root.isLive ? root.urgentColor : (root.isPostponed ? Commons.Color.warning : root.mutedColor)
          font.pixelSize: Style.font.bodySmall
          font.bold: root.isLive || root.isUpcoming
          elide: Text.ElideRight
        }

        PlainText {
          visible: text !== ""
          width: parent.width
          horizontalAlignment: Text.AlignRight
          text: root.statusSecondaryText
          color: root.mutedColor
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    // Live matchup: pitcher/batter/count + bases
    Row {
      visible: root.hasMatchup
      width: parent.width
      spacing: Style.space(8)

      // Base diamond indicator (2B top, 3B bottom-left, 1B bottom-right)
      Item {
        id: basesDiamond
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true
        anchors.verticalCenter: parent.verticalCenter

        readonly property real baseSize: Style.space(8)
        readonly property real baseGap: Style.space(2)
        readonly property real baseDiag: baseSize * Math.SQRT2
        readonly property real baseStep: (baseSize + baseGap) * Math.SQRT1_2
        readonly property real centerBaseX: (width - baseSize) / 2
        readonly property real topBaseY: (baseDiag - baseSize) / 2

        width: Math.ceil(baseDiag + baseStep * 2)
        height: Math.ceil(baseDiag + baseStep)

        Repeater {
          model: [
            {
              on: !!(root.matchup && root.matchup.bases && root.matchup.bases.second),
              bx: basesDiamond.centerBaseX,
              by: basesDiamond.topBaseY
            },
            {
              on: !!(root.matchup && root.matchup.bases && root.matchup.bases.third),
              bx: basesDiamond.centerBaseX - basesDiamond.baseStep,
              by: basesDiamond.topBaseY + basesDiamond.baseStep
            },
            {
              on: !!(root.matchup && root.matchup.bases && root.matchup.bases.first),
              bx: basesDiamond.centerBaseX + basesDiamond.baseStep,
              by: basesDiamond.topBaseY + basesDiamond.baseStep
            }
          ]
          delegate: Rectangle {
            required property var modelData
            x: modelData.bx
            y: modelData.by
            width: basesDiamond.baseSize
            height: basesDiamond.baseSize
            rotation: 45
            antialiasing: true
            color: modelData.on ? root.urgentColor : Util.alpha(root.textColor, 0.24)
          }
        }
      }

      PlainText {
        width: Math.max(0, parent.width - basesDiamond.width - Style.space(8))
        anchors.verticalCenter: parent.verticalCenter
        text: root.matchupText
        color: root.mutedColor
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    PlainText {
      visible: text !== ""
      width: parent.width
      text: root.subtitleText
      color: root.mutedColor
      font.pixelSize: Style.font.caption
      elide: root.expanded ? Text.ElideNone : Text.ElideRight
      wrapMode: root.expanded ? Text.WordWrap : Text.NoWrap
    }

    // Expandable details on click
    Item {
      id: detailsWrap
      width: parent.width
      height: (root.expanded && root.hasExpandedDetails) ? detailsCol.implicitHeight : 0
      opacity: (root.expanded && root.hasExpandedDetails) ? 1 : 0
      visible: height > 0
      clip: true

      Behavior on height {
        NumberAnimation {
          duration: Style.duration(root.expanded ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(root.expanded ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }

      Column {
        id: detailsCol
        width: parent.width
        spacing: Style.space(5)

        Rectangle {
          width: parent.width
          height: Style.spacing.hairline
          color: Util.alpha(root.textColor, 0.2)
        }

        // Inning-by-inning box score (R / H / E)
        Column {
          visible: root.hasBoxScore
          width: parent.width
          spacing: Style.space(2)

          // Box header
          Row {
            width: parent.width
            spacing: Style.space(2)

            PlainText {
              width: Style.space(34)
              text: ""
              font.pixelSize: Style.font.caption
            }

            Repeater {
              model: root.boxInnings
              delegate: PlainText {
                required property var modelData
                width: Style.space(16)
                horizontalAlignment: Text.AlignHCenter
                text: Commons.I18n.formatNumber(modelData.num)
                color: root.isLive && root.game && root.game.linescore && root.game.linescore.inning === modelData.num
                  ? root.urgentColor
                  : root.mutedColor
                font.pixelSize: Style.font.caption
                font.bold: root.isLive && root.game && root.game.linescore && root.game.linescore.inning === modelData.num
              }
            }

            Item { width: Style.space(4); height: 1 }

            PlainText { width: Style.space(20); horizontalAlignment: Text.AlignRight; text: root.strings.t("box.runs"); color: root.mutedColor; font.pixelSize: Style.font.caption; font.bold: true }
            PlainText { width: Style.space(20); horizontalAlignment: Text.AlignRight; text: root.strings.t("box.hits"); color: root.mutedColor; font.pixelSize: Style.font.caption; font.bold: true }
            PlainText { width: Style.space(20); horizontalAlignment: Text.AlignRight; text: root.strings.t("box.errors"); color: root.mutedColor; font.pixelSize: Style.font.caption; font.bold: true }
          }

          // Away & Home lines
          Repeater {
            model: root.game ? [
              {
                side: root.game.away,
                isHome: false,
                hits: root.game.linescore ? root.game.linescore.awayHits : null,
                errors: root.game.linescore ? root.game.linescore.awayErrors : null
              },
              {
                side: root.game.home,
                isHome: true,
                hits: root.game.linescore ? root.game.linescore.homeHits : null,
                errors: root.game.linescore ? root.game.linescore.homeErrors : null
              }
            ] : []

            delegate: Row {
              id: rowDelegate
              required property var modelData
              width: parent.width
              spacing: Style.space(2)

              PlainText {
                width: Style.space(34)
                text: modelData.side ? modelData.side.abbr : ""
                color: root.textColor
                font.pixelSize: Style.font.caption
                font.bold: !!modelData.side && modelData.side.isWinner
              }

              Repeater {
                model: root.boxInnings
                delegate: PlainText {
                  required property var modelData
                  width: Style.space(16)
                  horizontalAlignment: Text.AlignHCenter
                  text: {
                    var val = rowDelegate.modelData.isHome ? modelData.homeRuns : modelData.awayRuns
                    return (val !== null && val !== undefined) ? Commons.I18n.formatNumber(val) : "·"
                  }
                  color: {
                    var val = rowDelegate.modelData.isHome ? modelData.homeRuns : modelData.awayRuns
                    return (val !== null && val !== undefined && val > 0) ? root.textColor : root.mutedColor
                  }
                  font.pixelSize: Style.font.caption
                }
              }

              Item { width: Style.space(4); height: 1 }

              PlainText {
                width: Style.space(20)
                horizontalAlignment: Text.AlignRight
                text: modelData.side && modelData.side.score !== null ? Commons.I18n.formatNumber(modelData.side.score) : "-"
                color: root.textColor
                font.pixelSize: Style.font.caption
                font.bold: true
              }
              PlainText {
                width: Style.space(20)
                horizontalAlignment: Text.AlignRight
                text: modelData.hits !== null && modelData.hits !== undefined ? Commons.I18n.formatNumber(modelData.hits) : "-"
                color: root.mutedColor
                font.pixelSize: Style.font.caption
              }
              PlainText {
                width: Style.space(20)
                horizontalAlignment: Text.AlignRight
                text: modelData.errors !== null && modelData.errors !== undefined ? Commons.I18n.formatNumber(modelData.errors) : "-"
                color: root.mutedColor
                font.pixelSize: Style.font.caption
              }
            }
          }
        }

        // Full live matchup names (pitcher, batter, on-deck)
        PlainText {
          visible: root.liveDetailText !== ""
          width: parent.width
          text: root.liveDetailText
          color: root.textColor
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        // Final game pitching decisions
        PlainText {
          visible: root.decisionsText !== ""
          width: parent.width
          text: root.decisionsText
          color: root.textColor
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        // Team records
        PlainText {
          visible: root.recordSummaryText !== ""
          width: parent.width
          text: root.recordSummaryText
          color: root.mutedColor
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
