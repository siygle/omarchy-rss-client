import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Rectangle {
  id: root

  property string icon: ""
  property string tip: ""
  property color foreground: Commons.Color.foreground
  property color iconColor: foreground
  property string fontFamily: Style.font.family
  property bool iconBold: false
  property real iconSize: Math.round(Style.font.body * 1.15)
  property real iconOpacity: 1.0
  property bool active: true
  property color hoverColor: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.08)
  property color baseColor: "transparent"

  readonly property bool hovered: btnMouse.containsMouse

  signal clicked()

  width: Style.space(30)
  height: Style.space(30)
  radius: Style.space(4)
  color: btnMouse.containsMouse && root.active ? root.hoverColor : root.baseColor

  Behavior on color { ColorAnimation { duration: Style.duration(80) } }

  Text {
    anchors.centerIn: parent
    text: root.icon
    textFormat: Text.PlainText
    font.family: root.fontFamily
    font.pixelSize: root.iconSize
    font.bold: root.iconBold
    color: root.iconColor
    opacity: root.iconOpacity
  }

  MouseArea {
    id: btnMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: root.active ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: if (root.active) root.clicked()
  }

  Loader {
    anchors.fill: parent
    active: btnMouse.containsMouse && root.tip !== ""
    sourceComponent: PanelToolTip {
      visible: btnMouse.containsMouse && root.tip !== ""
      text: root.tip
    }
  }
}
