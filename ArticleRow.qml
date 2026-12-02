import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/model.mjs" as Model

Item {
  id: root

  property var item: ({})
  property bool isRead: false
  property bool isSelected: false
  property string categoryName: ""
  property color contentForeground: Commons.Color.foreground
  property string contentFontFamily: Style.font.family
  property var uiFont: Model.uiFontMetrics(Style.font.body)

  signal activated()
  signal openExternal()
  signal toggleRead()

  height: Math.max(Style.space(42), root.uiFont.body + root.uiFont.caption + Style.space(20))
  width: parent ? parent.width : 300

  readonly property color mutedColor: Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.45)
  readonly property bool actionHovered: markBtn.hovered || linkBtn.hovered
  readonly property bool hovered: mouseArea.containsMouse || actionHovered

  Rectangle {
    anchors.fill: parent
    radius: Style.space(4)
    color: root.isSelected
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14)
      : (root.hovered ? Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.05) : "transparent")

    Behavior on color { ColorAnimation { duration: Style.duration(80) } }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.activated()
  }

  // Unread dot indicator
  Item {
    id: unreadDot
    anchors.left: parent.left
    anchors.leftMargin: Style.space(4)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(8)
    height: parent.height

    Rectangle {
      anchors.centerIn: parent
      width: root.isRead ? Style.space(4) : Style.space(6)
      height: width
      radius: width / 2
      color: root.isRead ? "transparent" : Commons.Color.accent
      border.color: root.isRead ? Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.15) : "transparent"
      border.width: 1
    }
  }

  // Action buttons visible on hover or selection (anchored right)
  Row {
    id: actionRow
    visible: root.hovered || root.isSelected
    anchors.right: parent.right
    anchors.rightMargin: Style.space(4)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(2)

    IconButton {
      id: markBtn
      width: Style.space(22)
      height: Style.space(22)
      icon: root.isRead ? "󰄱" : "󰄬"
      iconSize: root.uiFont.caption
      fontFamily: root.contentFontFamily
      foreground: root.contentForeground
      iconColor: root.isRead ? root.mutedColor : Commons.Color.accent
      hoverColor: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
      tip: root.isRead ? "Mark as unread" : "Mark as read"
      onClicked: root.toggleRead()
    }

    IconButton {
      id: linkBtn
      width: Style.space(22)
      height: Style.space(22)
      icon: "󰌹"
      iconSize: root.uiFont.caption
      fontFamily: root.contentFontFamily
      foreground: root.contentForeground
      iconColor: root.mutedColor
      hoverColor: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
      tip: "Open in browser"
      onClicked: root.openExternal()
    }
  }

  // Title and metadata column (stretches to fill available space)
  Column {
    id: textCol
    anchors.left: unreadDot.right
    anchors.leftMargin: Style.space(6)
    anchors.right: actionRow.visible ? actionRow.left : parent.right
    anchors.rightMargin: Style.space(4)
    anchors.verticalCenter: parent.verticalCenter
    spacing: 1

    Text {
      width: parent.width
      text: root.item.title || "Untitled"
      elide: Text.ElideRight
      textFormat: Text.PlainText
      font.family: root.contentFontFamily
      font.pixelSize: root.uiFont.body
      font.bold: !root.isRead
      color: root.isRead ? root.mutedColor : root.contentForeground
    }

    Text {
      width: parent.width
      text: {
        var parts = []
        if (root.categoryName) parts.push(root.categoryName)
        if (root.item.feedName) parts.push(root.item.feedName)
        var rel = Model.relativeTime(root.item.pubDateMs)
        if (rel) parts.push(rel)
        return parts.join(" · ")
      }
      elide: Text.ElideRight
      textFormat: Text.PlainText
      font.family: root.contentFontFamily
      font.pixelSize: root.uiFont.caption
      color: root.mutedColor
    }
  }
}
