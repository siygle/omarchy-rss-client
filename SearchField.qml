import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/model.mjs" as Model

Item {
  id: root

  property alias text: input.text
  property string placeholderText: "Search articles... (/)"
  property color contentForeground: Commons.Color.foreground
  property string contentFontFamily: Style.font.family
  property var uiFont: Model.uiFontMetrics(Style.font.body)

  signal cleared()

  function focusField() {
    input.forceActiveFocus()
  }

  function clearField() {
    input.text = ""
    root.cleared()
  }

  height: Math.max(Style.space(28), root.uiFont.body + Style.space(16))
  implicitWidth: 160

  Rectangle {
    anchors.fill: parent
    radius: Style.space(4)
    color: input.activeFocus
      ? Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.08)
      : Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.04)
    border.color: input.activeFocus ? Commons.Color.accent : Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.1)
    border.width: 1

    Behavior on color { ColorAnimation { duration: Style.duration(80) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(80) } }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(4)

      Text {
        text: "󰍉"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.caption
        color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
      }

      SafeTextInput {
        id: input
        Layout.fillWidth: true
        Layout.fillHeight: true
        maximumLength: 256
        verticalAlignment: Text.AlignVCenter
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.body
        color: root.contentForeground
        selectByMouse: true
        clip: true

        Text {
          anchors.fill: parent
          text: root.placeholderText
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.body
          color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.3)
          visible: !input.text && !input.activeFocus
          verticalAlignment: Text.AlignVCenter
        }
      }

      Text {
        id: clearBtn
        visible: Boolean(input.text)
        text: "󰅖"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.caption
        color: clearMouse.containsMouse ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)

        MouseArea {
          id: clearMouse
          anchors.fill: parent
          anchors.margins: -Style.space(4)
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.clearField()
        }
      }
    }
  }
}
