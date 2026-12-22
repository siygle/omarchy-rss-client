import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.siygle.omarchy-rss-client"
  ipcTarget: "io.github.siygle.omarchy-rss-client"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var store: null

  // Views: "reader" | "settings" | "subscriptions" | "summary"
  property string currentView: "reader"
  property string subscriptionsReturnView: "settings"
  property string settingsReturnView: "reader"

  readonly property var barIdentity: hostWidget || root
  readonly property color contentForeground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

  onOpenedChanged: {
    if (!root.opened && root.store) {
      root.store.clearImportMessage()
    }
  }

  function open() {
    root.currentView = "reader"
    root.subscriptionsReturnView = "settings"
    root.settingsReturnView = "reader"
    if (root.store) root.store.clearImportMessage()
    root.controller.show()
  }

  function close() {
    if (root.store) root.store.clearImportMessage()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function openAddFeed() {
    root.subscriptionsReturnView = "reader"
    root.currentView = "subscriptions"
    Qt.callLater(function() {
      if (subsView && typeof subsView.startAddFeed === "function") subsView.startAddFeed()
    })
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: readerView.articleOpen || (root.currentView === "summary" && summaryView.zenMode)
      ? panel.fittedContentWidth(panel.availableCardWidth)
      : panel.fittedContentWidth(Style.space(460))
    contentHeight: readerView.articleOpen || (root.currentView === "summary" && summaryView.zenMode)
      ? panel.cappedContentHeight(panel.availableCardHeight)
      : panel.fittedContentHeight(Style.space(520))

    // The shell eases the card's height between sizes but snaps its width,
    // so ease the width the same way while the panel is on screen.
    Behavior on contentWidth {
      enabled: panel.open
      NumberAnimation {
        duration: Style.duration(200)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.currentView === "subscriptions") {
          if (subsView.handleEscape()) return
          root.currentView = root.subscriptionsReturnView
        } else if (root.currentView === "summary") {
          if (summaryView.handleEscape()) return
          root.currentView = "reader"
        } else if (root.currentView === "settings") {
          root.currentView = root.settingsReturnView
        } else if (readerView.articleOpen) {
          readerView.closeArticle()
        } else if (readerView.drawerOpen) {
          readerView.drawerOpen = false
        } else {
          root.close()
        }
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Keys.onPressed: function(event) {
        // If a text field has active focus, let it handle standard typing
        var activeItem = keyCatcher.activeFocusItem
        if (activeItem && (activeItem instanceof TextInput || activeItem instanceof TextEdit || activeItem.selectByMouse !== undefined)) {
          if (event.key === Qt.Key_Escape) {
            keyCatcher.forceActiveFocus()
            event.accepted = true
          }
          return
        }

        if (root.currentView === "reader") {
          if (readerView.articleOpen) {
            var article = readerView.articleView
            if (event.key === Qt.Key_O) {
              readerView.openExternalItem(readerView.openedArticle)
            } else if (event.key === Qt.Key_N) {
              readerView.openAdjacentUnread(1)
            } else if (event.key === Qt.Key_P) {
              readerView.openAdjacentUnread(-1)
            } else if (event.key === Qt.Key_M) {
              readerView.toggleReadItem(readerView.openedArticle)
            } else if (event.key === Qt.Key_F) {
              if (!article.isFetchingFull) readerView.fetchFullArticle(readerView.openedArticle)
            } else if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal) {
              readerView.updateReaderPreferences(readerView.readerFontSize + 1, readerView.readerLineHeight)
            } else if (event.key === Qt.Key_Minus) {
              readerView.updateReaderPreferences(readerView.readerFontSize - 1, readerView.readerLineHeight)
            } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
              article.scrollLine(1)
            } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
              article.scrollLine(-1)
            } else if (event.key === Qt.Key_PageDown || (event.key === Qt.Key_Space && !(event.modifiers & Qt.ShiftModifier))) {
              article.scrollPage(1)
            } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Space) {
              article.scrollPage(-1)
            } else if (event.key === Qt.Key_Home) {
              article.scrollToEdge(false)
            } else if (event.key === Qt.Key_End) {
              article.scrollToEdge(true)
            } else {
              return
            }
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
            readerView.selectNextArticle()
            event.accepted = true
          } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            readerView.selectPrevArticle()
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            readerView.activateCurrentArticle()
            event.accepted = true
          } else if (event.key === Qt.Key_M) {
            readerView.toggleReadCurrentArticle()
            event.accepted = true
          } else if (event.key === Qt.Key_A) {
            readerView.markAllRead()
            event.accepted = true
          } else if (event.key === Qt.Key_R) {
            if (root.store) root.store.fetchFeed()
            event.accepted = true
          } else if (event.key === Qt.Key_Slash) {
            readerView.focusSearch()
            event.accepted = true
          } else if (event.key === Qt.Key_C) {
            readerView.toggleCategoryDrawer()
            event.accepted = true
          } else if (event.key === Qt.Key_S) {
            root.currentView = "summary"
            event.accepted = true
          }
        } else if (root.currentView === "summary") {
          if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
            summaryView.scrollBy(64)
            event.accepted = true
          } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            summaryView.scrollBy(-64)
            event.accepted = true
          } else if (event.key === Qt.Key_PageDown || (event.key === Qt.Key_Space && !(event.modifiers & Qt.ShiftModifier))) {
            summaryView.scrollPage(1)
            event.accepted = true
          } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Space) {
            summaryView.scrollPage(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_Home) {
            summaryView.scrollToEdge(false)
            event.accepted = true
          } else if (event.key === Qt.Key_End) {
            summaryView.scrollToEdge(true)
            event.accepted = true
          } else if (event.key === Qt.Key_M) {
            summaryView.markSummarizedRead()
            event.accepted = true
          } else if (event.key === Qt.Key_Z) {
            summaryView.zenMode = !summaryView.zenMode
            event.accepted = true
          }
        }
      }

      Item {
        anchors.fill: parent
        anchors.leftMargin: Style.space(12)
        anchors.rightMargin: Style.space(12)
        anchors.topMargin: Style.space(10)
        anchors.bottomMargin: Style.space(10)

        // 1. Primary Reader View
        ReaderView {
          id: readerView
          anchors.fill: parent
          visible: root.currentView === "reader"
          store: root.store
          contentForeground: root.contentForeground
          contentFontFamily: root.contentFontFamily

          onOpenSettingsRequested: {
            root.settingsReturnView = "reader"
            root.currentView = "settings"
          }
          onOpenSummaryRequested: root.currentView = "summary"
          onAddFeedRequested: root.openAddFeed()
          onRefreshRequested: if (root.store) root.store.fetchFeed()
        }

        // 2. Settings Home View
        SettingsView {
          id: settingsView
          anchors.fill: parent
          visible: root.currentView === "settings"
          store: root.store
          contentForeground: root.contentForeground
          contentFontFamily: root.contentFontFamily

          onBackRequested: root.currentView = root.settingsReturnView
          onManageSubscriptionsRequested: {
            root.subscriptionsReturnView = "settings"
            root.currentView = "subscriptions"
          }
          onImportOpmlRequested: if (root.store) root.store.requestOpmlFileImport()
          onExportOpmlRequested: if (root.store) root.store.requestOpmlFileExport()
        }

        // 3. Subscriptions Subview
        SubscriptionsView {
          id: subsView
          anchors.fill: parent
          visible: root.currentView === "subscriptions"
          store: root.store
          contentForeground: root.contentForeground
          contentFontFamily: root.contentFontFamily

          onBackRequested: root.currentView = root.subscriptionsReturnView
        }

        // 4. AI Summary View
        SummaryView {
          id: summaryView
          anchors.fill: parent
          visible: root.currentView === "summary"
          store: root.store
          activeReaderCategory: readerView.currentCategory
          contentForeground: root.contentForeground
          contentFontFamily: root.contentFontFamily

          onBackRequested: root.currentView = "reader"
          onOpenSettingsRequested: {
            root.settingsReturnView = "summary"
            root.currentView = "settings"
          }
        }
      }
    }
  }
}
