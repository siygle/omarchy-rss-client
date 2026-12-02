import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/model.mjs" as Model

Item {
  id: root

  property var categories: []
  property string selectedCategory: "all"
  property bool isOpen: false
  property color contentForeground: Commons.Color.foreground
  property string contentFontFamily: Style.font.family
  property var uiFont: Model.uiFontMetrics(Style.font.body)

  signal categorySelected(string categoryId)
  signal closeRequested()

  readonly property int targetWidth: Style.space(142)

  width: root.isOpen ? targetWidth : 0
  clip: true

  Behavior on width {
    NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic }
  }

  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.02)
    border.color: Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.08)
    border.width: 1
    radius: Style.space(4)

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: Style.space(6)
      spacing: Style.space(5)

      Text {
        Layout.fillWidth: true
        text: "CATEGORIES"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.caption
        font.bold: true
        color: Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.45)
      }

      ListView {
        id: catList
        Layout.fillWidth: true
        Layout.fillHeight: true
        model: root.categories || []
        spacing: Style.space(4)
        clip: true

        delegate: Rectangle {
          id: catRow
          width: catList.width
          height: Math.max(Style.space(30), root.uiFont.caption + Style.space(18))
          radius: Style.space(4)

          readonly property bool isCurrent: (modelData.id || "all").toLowerCase() === root.selectedCategory.toLowerCase()
          readonly property bool hovered: rowMouse.containsMouse

          color: isCurrent
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
            : (hovered ? Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.07) : Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.035))
          border.color: isCurrent
            ? Commons.Color.accent
            : (hovered ? Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.14) : Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.07))
          border.width: 1

          Behavior on color { ColorAnimation { duration: Style.duration(80) } }
          Behavior on border.color { ColorAnimation { duration: Style.duration(80) } }

          Item {
            anchors.fill: parent
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)

            Rectangle {
              id: countBadge
              visible: (modelData.unreadCount || 0) > 0
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              height: Math.max(Style.space(16), badgeText.implicitHeight + Style.space(4))
              width: Math.max(height, badgeText.implicitWidth + Style.space(6))
              radius: height / 2
              color: isCurrent ? Commons.Color.accent : Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.12)

              Text {
                id: badgeText
                anchors.centerIn: parent
                text: String(modelData.unreadCount || 0)
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                font.bold: true
                color: isCurrent ? Commons.Color.background : root.contentForeground
              }
            }

            Text {
              anchors.left: parent.left
              anchors.right: countBadge.visible ? countBadge.left : parent.right
              anchors.rightMargin: countBadge.visible ? Style.space(6) : 0
              anchors.verticalCenter: parent.verticalCenter
              text: modelData.name || "All"
              elide: Text.ElideRight
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              font.bold: isCurrent
              color: isCurrent ? Commons.Color.accent : Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.85)
            }
          }

          MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.categorySelected(modelData.id || "all")
          }
        }
      }
    }
  }
}
