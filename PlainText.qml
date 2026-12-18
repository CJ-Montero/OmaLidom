import QtQuick
import qs.Commons
import qs.Commons as Commons

// Plain-text wrapper so external API strings can never promote to rich text.
Text {
  textFormat: Text.PlainText
  color: Commons.Color.popups.text
  font.family: Style.font.family
  font.pixelSize: Style.font.body
  renderType: Text.NativeRendering
}
