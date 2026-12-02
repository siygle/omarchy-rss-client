import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.siygle.omarchy-rss-client"

  property bool preloadPanel: false
  property bool _pendingOpen: false

  readonly property alias store: rssStore
  readonly property int badgeCount: rssStore.badgeCount
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function open() {
    if (panelLoader.item) {
      panelLoader.item.open()
    } else {
      root._pendingOpen = true
      panelLoader.active = true
    }
  }

  function close() {
    root._pendingOpen = false
    rssStore.clearImportMessage()
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (root.opened) root.close()
    else root.open()
  }

  function closeForPopoutSwitch() {
    root._pendingOpen = false
    rssStore.clearImportMessage()
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  RssStore {
    id: rssStore
    hostWidget: root
    onClosePanelRequested: root.close()
  }

  Loader {
    id: panelLoader
    active: root.preloadPanel
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      if (root._pendingOpen && item) {
        root._pendingOpen = false
        item.open()
      }
    }
  }

  Binding { target: panelLoader.item; property: "bar"; value: root.bar; when: panelLoader.status === Loader.Ready }
  Binding { target: panelLoader.item; property: "settings"; value: root.settings; when: panelLoader.status === Loader.Ready }
  Binding { target: panelLoader.item; property: "anchorItem"; value: button; when: panelLoader.status === Loader.Ready }
  Binding { target: panelLoader.item; property: "hostWidget"; value: root; when: panelLoader.status === Loader.Ready }
  Binding { target: panelLoader.item; property: "store"; value: rssStore; when: panelLoader.status === Loader.Ready }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰑫"
    tooltipText: root.badgeCount > 0 ? ("Omarchy RSS Client · " + root.badgeCount + " unread") : "Omarchy RSS Client"
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.togglePanel()
    }
  }
}
