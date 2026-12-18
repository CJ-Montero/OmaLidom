import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Column {
  id: root

  required property var standings
  required property var strings
  property string favoriteTeam: ""
  property color textColor: Commons.Color.popups.text
  property color mutedColor: Util.alpha(textColor, 0.62)
  property color accentColor: Commons.Color.accent

  signal toggleFavorite(string abbr)

  readonly property var teams: standings && Array.isArray(standings.teams) ? standings.teams : []
  readonly property int qualifyCount: standings && standings.qualifyCount ? standings.qualifyCount : 4

  width: parent ? parent.width : Style.space(340)
  spacing: Style.space(6)

  PlainText {
    visible: root.teams.length === 0
    width: parent.width
    text: root.strings.t("state.emptyStandings")
    color: root.mutedColor
    font.pixelSize: Style.font.bodySmall
    font.italic: true
  }

  // Column header
  Item {
    visible: root.teams.length > 0
    width: parent.width
    height: Style.space(18)

    PlainText {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      text: "#"
      color: root.mutedColor
      font.pixelSize: Style.font.caption
      font.bold: true
      width: Style.space(18)
    }

    PlainText {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(24)
      anchors.verticalCenter: parent.verticalCenter
      text: root.strings.t("standings.team")
      color: root.mutedColor
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    Row {
      anchors.right: parent.right
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)

      PlainText { width: Style.space(26); horizontalAlignment: Text.AlignRight; text: root.strings.t("standings.wins"); color: root.mutedColor; font.pixelSize: Style.font.caption; font.bold: true }
      PlainText { width: Style.space(26); horizontalAlignment: Text.AlignRight; text: root.strings.t("standings.losses"); color: root.mutedColor; font.pixelSize: Style.font.caption; font.bold: true }
      PlainText { width: Style.space(38); horizontalAlignment: Text.AlignRight; text: root.strings.t("standings.pct"); color: root.mutedColor; font.pixelSize: Style.font.caption; font.bold: true }
      PlainText { width: Style.space(34); horizontalAlignment: Text.AlignRight; text: root.strings.t("standings.gb"); color: root.mutedColor; font.pixelSize: Style.font.caption; font.bold: true }
      PlainText { width: Style.space(34); horizontalAlignment: Text.AlignRight; text: root.strings.t("standings.streak"); color: root.mutedColor; font.pixelSize: Style.font.caption; font.bold: true }
    }
  }

  Repeater {
    model: root.teams

    Column {
      id: teamDelegate
      required property var modelData
      required property int index

      readonly property bool isFavorite: root.favoriteTeam !== "" && modelData.abbr === root.favoriteTeam
      readonly property bool showCutoff: (index + 1) === root.qualifyCount && (index + 1) < root.teams.length
      readonly property string streakText: {
        if (!modelData.streakNumber) return "-"
        var n = Commons.I18n.formatNumber(modelData.streakNumber)
        if (modelData.streakType === "wins") return root.strings.t("streak.win").replace("%1", n)
        if (modelData.streakType === "losses") return root.strings.t("streak.loss").replace("%1", n)
        return "-"
      }

      width: parent.width
      spacing: Style.space(4)

      BorderSurface {
        id: rowCard
        width: parent.width
        height: Style.space(30)
        radius: Style.spacing.labelGap
        color: teamDelegate.isFavorite
          ? Style.selectedFillFor(root.textColor, root.accentColor)
          : (teamMouse.containsMouse ? Style.hoverFillFor(root.textColor, root.accentColor) : "transparent")
        borderSpec: teamDelegate.isFavorite
          ? Border.controlSpec("normal", root.textColor, root.accentColor)
          : Border.none()

        MouseArea {
          id: teamMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.toggleFavorite(teamDelegate.modelData.abbr)
        }

        PlainText {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(18)
          text: Commons.I18n.formatNumber(teamDelegate.modelData.rank)
          color: (teamDelegate.index < root.qualifyCount) ? root.textColor : root.mutedColor
          font.pixelSize: Style.font.bodySmall
          font.bold: teamDelegate.index === 0
        }

        Row {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(22)
          anchors.right: statsRow.left
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(5)

          PlainText {
            id: favIcon
            text: teamDelegate.isFavorite ? "󰓎" : "󰓒"
            color: teamDelegate.isFavorite ? root.accentColor : root.mutedColor
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
          }

          PlainText {
            text: teamDelegate.modelData.shortName
            color: root.textColor
            font.pixelSize: Style.font.bodySmall
            font.bold: teamDelegate.isFavorite || teamDelegate.index === 0
            elide: Text.ElideRight
            width: Math.max(0, parent.width - favIcon.implicitWidth - Style.space(5))
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Row {
          id: statsRow
          anchors.right: parent.right
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          PlainText { width: Style.space(26); horizontalAlignment: Text.AlignRight; text: Commons.I18n.formatNumber(teamDelegate.modelData.wins); color: root.textColor; font.pixelSize: Style.font.bodySmall }
          PlainText { width: Style.space(26); horizontalAlignment: Text.AlignRight; text: Commons.I18n.formatNumber(teamDelegate.modelData.losses); color: root.textColor; font.pixelSize: Style.font.bodySmall }
          PlainText { width: Style.space(38); horizontalAlignment: Text.AlignRight; text: teamDelegate.modelData.pct; color: root.mutedColor; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
          PlainText { width: Style.space(34); horizontalAlignment: Text.AlignRight; text: teamDelegate.modelData.gb; color: root.mutedColor; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
          PlainText {
            width: Style.space(34)
            horizontalAlignment: Text.AlignRight
            text: teamDelegate.streakText
            color: teamDelegate.modelData.streakType === "wins"
              ? root.accentColor
              : (teamDelegate.modelData.streakType === "losses" ? Commons.Color.urgent : root.mutedColor)
            font.pixelSize: Style.font.caption
            anchors.verticalCenter: parent.verticalCenter
          }
        }
      }

      // Playoff qualification cutoff line
      Item {
        visible: teamDelegate.showCutoff
        width: parent.width
        height: Style.space(14)

        Rectangle {
          anchors.left: parent.left
          anchors.right: cutoffLabel.left
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          height: Style.spacing.hairline
          color: Util.alpha(root.accentColor, 0.45)
        }

        PlainText {
          id: cutoffLabel
          anchors.centerIn: parent
          text: root.strings.t("standings.playoffLine").replace("%1", Commons.I18n.formatNumber(root.qualifyCount))
          color: root.mutedColor
          font.pixelSize: Style.font.caption
        }

        Rectangle {
          anchors.left: cutoffLabel.right
          anchors.leftMargin: Style.space(6)
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          height: Style.spacing.hairline
          color: Util.alpha(root.accentColor, 0.45)
        }
      }
    }
  }
}
