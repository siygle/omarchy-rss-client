import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/model.mjs" as Model

Item {
  id: root

  property var store: null
  property color contentForeground: Commons.Color.foreground
  property string contentFontFamily: Style.font.family
  property var uiFont: store ? store.uiFont : Model.uiFontMetrics(Style.font.body)

  readonly property var items: store ? store.items : []
  readonly property var subscriptions: store ? store.subscriptions : []
  readonly property var categories: store ? store.categories : []
  readonly property var feedCategoryMap: store ? store.feedCategoryMap : ({})
  readonly property var readSet: store ? store.readSet : []
  readonly property string emptyCopy: store ? store.emptyCopy : "Add feed URLs in Settings."
  readonly property int itemsPerPage: store ? store.itemsPerPage : 10
  readonly property bool unreadOnlyDefault: store ? store.unreadOnlyDefault : false
  readonly property int readerFontSize: store ? store.readerFontSize : 16
  readonly property real readerLineHeight: store ? store.readerLineHeight : 1.3
  readonly property var articleContentMap: store ? store.articleContentMap : ({})
  readonly property string articleFetchIdentity: store ? store.articleFetchIdentity : ""
  readonly property string articleFetchStatus: store ? store.articleFetchStatus : ""
  readonly property bool isFetching: store ? store.isFetching : false
  readonly property int totalFeeds: store ? store.totalFeeds : 0
  readonly property int completedFeeds: store ? store.completedFeeds : 0
  readonly property int failedFeeds: store ? store.failedFeeds : 0

  property string currentCategory: "all"
  property bool unreadOnly: unreadOnlyDefault
  property string searchQuery: ""
  property int currentPage: 0
  property int selectedIndex: 0
  property bool drawerOpen: false
  property var openedArticle: null
  property bool articleZenMode: false
  property bool markAllReadConfirming: false
  readonly property bool articleOpen: root.openedArticle !== null
  property alias articleView: articleDetailView

  signal openSettingsRequested()
  signal openSummaryRequested()
  signal addFeedRequested()
  signal refreshRequested()

  function toggleCategoryDrawer() {
    root.drawerOpen = !root.drawerOpen
  }

  function focusSearch() {
    searchField.focusField()
  }

  function selectNextArticle() {
    if (pageArticles.length === 0) return
    root.selectedIndex = Math.min(pageArticles.length - 1, root.selectedIndex + 1)
  }

  function selectPrevArticle() {
    if (pageArticles.length === 0) return
    root.selectedIndex = Math.max(0, root.selectedIndex - 1)
  }

  function activateCurrentArticle() {
    if (pageArticles.length === 0) return
    var item = pageArticles[root.selectedIndex]
    if (item) root.activateItem(item)
  }

  function toggleReadCurrentArticle() {
    if (pageArticles.length === 0) return
    var item = pageArticles[root.selectedIndex]
    if (item) root.toggleReadItem(item)
  }

  function activateItem(item) {
    if (!item) return
    root.articleZenMode = false
    root.openedArticle = item
    if (root.store) root.store.markItemRead(item)
  }

  // Steps to the nearest unread article in the current category/search,
  // keeping the reading mode (zen or not) the user is in.
  function openAdjacentUnread(direction) {
    var next = direction < 0 ? root.prevUnreadArticle : root.nextUnreadArticle
    if (!next) return
    var zen = root.articleZenMode
    root.activateItem(next)
    root.articleZenMode = zen
    root.selectArticleInList(next)
  }

  function selectArticleInList(item) {
    var id = Model.itemIdentity(item)
    var perPage = Math.max(1, root.itemsPerPage)
    for (var i = 0; i < allFilteredArticles.length; i++) {
      if (Model.itemIdentity(allFilteredArticles[i]) === id) {
        root.currentPage = Math.floor(i / perPage)
        root.selectedIndex = i % perPage
        return
      }
    }
  }

  function openExternalItem(item) {
    if (!item) return
    if (root.store) {
      root.store.activateItem(item)
    } else {
      var url = Model.activateUrl(item)
      if (url) Qt.openUrlExternally(url)
    }
  }

  function closeArticle() {
    root.articleZenMode = false
    root.openedArticle = null
  }

  function fetchFullArticle(item) {
    if (root.store) root.store.fetchArticleContent(item)
  }

  function updateReaderPreferences(fontSize, lineHeight) {
    if (root.store) root.store.updateReaderPreferences(fontSize, lineHeight)
  }

  function toggleReadItem(item) {
    if (root.store) root.store.toggleReadItem(item)
  }

  function markAllRead() {
    if (!root.markAllReadConfirming) {
      root.markAllReadConfirming = true
      markAllReadConfirmTimer.restart()
      return
    }
    markAllReadConfirmTimer.stop()
    root.markAllReadConfirming = false
    if (root.store) root.store.markItemsRead(root.items)
  }

  Timer {
    id: markAllReadConfirmTimer
    interval: 3000
    repeat: false
    onTriggered: root.markAllReadConfirming = false
  }

  readonly property var allFilteredArticles: Model.filterReaderArticles(root.items, {
    category: root.currentCategory,
    unreadOnly: root.unreadOnly,
    search: root.searchQuery,
    readSet: root.readSet,
    subscriptions: root.subscriptions,
    alreadyEnriched: true
  })

  // Navigation ignores the unread-only filter so the opened article, which is
  // marked read on open, still anchors the search for its neighbours.
  readonly property var navigationArticles: root.articleOpen
    ? Model.filterReaderArticles(root.items, {
        category: root.currentCategory,
        unreadOnly: false,
        search: root.searchQuery,
        readSet: [],
        subscriptions: root.subscriptions,
        alreadyEnriched: true
      })
    : []
  readonly property var nextUnreadArticle: root.articleOpen ? Model.adjacentUnreadArticle(root.navigationArticles, root.readSet, root.openedArticle, 1) : null
  readonly property var prevUnreadArticle: root.articleOpen ? Model.adjacentUnreadArticle(root.navigationArticles, root.readSet, root.openedArticle, -1) : null

  readonly property int totalFilteredCount: allFilteredArticles.length
  readonly property int totalPages: Model.pageCount(allFilteredArticles, root.itemsPerPage)
  readonly property int effectivePage: Model.pageIndex(allFilteredArticles, root.currentPage, root.itemsPerPage)
  readonly property var pageArticles: Model.pageItems(allFilteredArticles, root.effectivePage, root.itemsPerPage)

  onTotalPagesChanged: {
    if (root.currentPage >= root.totalPages) {
      root.currentPage = Math.max(0, root.totalPages - 1)
      root.selectedIndex = 0
    }
  }

  onPageArticlesChanged: {
    if (root.selectedIndex >= root.pageArticles.length) {
      root.selectedIndex = Math.max(0, root.pageArticles.length - 1)
    }
  }

  readonly property int totalUnreadCount: root.store ? root.store.badgeCount : Model.unreadCount(root.items, root.readSet)
  readonly property bool hasCategories: (root.categories || []).length > 1

  onCurrentCategoryChanged: {
    root.currentPage = 0
    root.selectedIndex = 0
    root.openedArticle = null
    root.markAllReadConfirming = false
  }

  onUnreadOnlyChanged: {
    root.currentPage = 0
    root.selectedIndex = 0
    root.openedArticle = null
    root.markAllReadConfirming = false
  }

  onSearchQueryChanged: {
    root.currentPage = 0
    root.selectedIndex = 0
    root.openedArticle = null
    root.markAllReadConfirming = false
  }

  // 1. Header Bar
  Item {
    id: headerBar
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    height: Style.space(30)

    Text {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: {
        var subCount = (root.subscriptions || []).length
        return subCount + (subCount === 1 ? " feed" : " feeds") + " · " + root.totalUnreadCount + " unread"
      }
      textFormat: Text.PlainText
      font.family: root.contentFontFamily
      font.pixelSize: root.uiFont.caption
      font.bold: true
      color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.55)
    }

    Row {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(3)

      IconButton {
        icon: "󰚩"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        iconColor: (root.store && root.store.isSummarizing) ? Commons.Color.accent : root.contentForeground
        tip: "AI Summary (S)"
        onClicked: root.openSummaryRequested()
      }

      IconButton {
        icon: "󰐕"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Add feed"
        onClicked: root.addFeedRequested()
      }

      IconButton {
        icon: "󰑐"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        iconColor: root.isFetching ? Commons.Color.accent : root.contentForeground
        iconOpacity: root.isFetching ? 0.75 : 1.0
        tip: root.isFetching ? "Refreshing feeds…" : "Refresh feeds (R)"
        onClicked: root.refreshRequested()
      }

      // Mark all read action (requires a second click/key press to confirm)
      IconButton {
        width: root.markAllReadConfirming ? Style.space(72) : Style.space(30)
        icon: root.markAllReadConfirming ? "Confirm" : "󰄬"
        iconSize: root.markAllReadConfirming ? root.uiFont.caption : root.uiFont.icon
        iconBold: root.markAllReadConfirming
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        iconColor: root.markAllReadConfirming ? Commons.Color.accent : root.contentForeground
        baseColor: root.markAllReadConfirming
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
          : "transparent"
        hoverColor: root.markAllReadConfirming
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.24)
          : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
        border.color: root.markAllReadConfirming ? Commons.Color.accent : "transparent"
        border.width: root.markAllReadConfirming ? 1 : 0
        tip: root.markAllReadConfirming ? "Click again to mark all as read" : "Mark all as read (A)"
        onClicked: root.markAllRead()
      }

      IconButton {
        icon: "󰒓"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Settings"
        onClicked: root.openSettingsRequested()
      }
    }
  }

  // 2. Responsive Toolbar
  Item {
    id: toolbarBar
    anchors.top: headerBar.bottom
    anchors.topMargin: Style.space(6)
    anchors.left: parent.left
    anchors.right: parent.right
    height: Math.max(Style.space(28), root.uiFont.body + Style.space(16))

    Row {
      id: toolbarLeft
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(4)

      // Category Drawer Toggle (only if categories exist)
      IconButton {
        visible: root.hasCategories
        width: Style.space(26)
        height: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
        icon: "󰍜"
        iconSize: root.uiFont.body
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        iconColor: root.drawerOpen ? Commons.Color.accent : root.contentForeground
        baseColor: root.drawerOpen
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.2)
          : "transparent"
        border.color: root.drawerOpen ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
        border.width: 1
        tip: root.drawerOpen ? "Hide categories (C)" : "Show categories (C)"
        onClicked: root.toggleCategoryDrawer()
      }

      // Scope Pill Badge
      Rectangle {
        id: scopeBtn
        height: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
        width: scopeText.implicitWidth + Style.space(16)
        radius: Style.space(4)
        readonly property bool isCustomCat: root.currentCategory.toLowerCase() !== "all"
        color: isCustomCat
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
          : (scopeHover.containsMouse ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08) : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.04))
        border.color: isCustomCat
          ? Commons.Color.accent
          : (scopeHover.containsMouse ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.18) : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1))
        border.width: 1

        Behavior on color { ColorAnimation { duration: Style.duration(80) } }
        Behavior on border.color { ColorAnimation { duration: Style.duration(80) } }

        Text {
          id: scopeText
          anchors.centerIn: parent
          text: root.currentCategory.toLowerCase() === "all" ? "All feeds" : root.currentCategory
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.caption
          font.bold: true
          color: scopeBtn.isCustomCat ? Commons.Color.accent : root.contentForeground
        }

        MouseArea {
          id: scopeHover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (root.currentCategory.toLowerCase() !== "all") {
              root.currentCategory = "all"
            } else if (root.hasCategories) {
              root.toggleCategoryDrawer()
            }
          }
        }

        Loader {
          anchors.fill: parent
          active: scopeHover.containsMouse && (scopeBtn.isCustomCat || root.hasCategories)
          sourceComponent: PanelToolTip {
            visible: scopeHover.containsMouse
            text: scopeBtn.isCustomCat ? "Show all feeds" : "Choose a category"
          }
        }
      }

      // Unread-Only Toggle Chip
      Rectangle {
        id: unreadBtn
        height: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
        width: unreadText.implicitWidth + Style.space(18)
        radius: Style.space(4)
        color: root.unreadOnly
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
          : (unreadHover.containsMouse ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08) : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.04))
        border.color: root.unreadOnly
          ? Commons.Color.accent
          : (unreadHover.containsMouse ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.18) : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1))
        border.width: 1

        Behavior on color { ColorAnimation { duration: Style.duration(80) } }
        Behavior on border.color { ColorAnimation { duration: Style.duration(80) } }

        Row {
          anchors.centerIn: parent
          spacing: Style.space(5)

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(5)
            height: width
            radius: width / 2
            color: root.unreadOnly ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
          }

          Text {
            id: unreadText
            text: "Unread"
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            font.bold: true
            color: root.unreadOnly ? Commons.Color.accent : root.contentForeground
          }
        }

        MouseArea {
          id: unreadHover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.unreadOnly = !root.unreadOnly
        }

        Loader {
          anchors.fill: parent
          active: unreadHover.containsMouse
          sourceComponent: PanelToolTip {
            visible: unreadHover.containsMouse
            text: root.unreadOnly ? "Show all articles" : "Show unread only"
          }
        }
      }
    }

    SearchField {
      id: searchField
      anchors.left: toolbarLeft.right
      anchors.leftMargin: Style.space(6)
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      contentForeground: root.contentForeground
      contentFontFamily: root.contentFontFamily
      uiFont: root.uiFont
      onTextChanged: root.searchQuery = text
      onCleared: root.searchQuery = ""
    }
  }

  // 3. Main Content Area (Drawer + Articles)
  Item {
    id: mainContentArea
    anchors.top: toolbarBar.bottom
    anchors.topMargin: Style.space(6)
    anchors.bottom: footerBar.top
    anchors.bottomMargin: Style.space(6)
    anchors.left: parent.left
    anchors.right: parent.right

    CategoryDrawer {
      id: catDrawer
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      isOpen: root.drawerOpen && root.hasCategories
      categories: root.categories || []
      selectedCategory: root.currentCategory
      contentForeground: root.contentForeground
      contentFontFamily: root.contentFontFamily
      uiFont: root.uiFont
      onCategorySelected: function(catId) { root.currentCategory = catId }
      onCloseRequested: root.drawerOpen = false
    }

    Item {
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.left: (catDrawer.width > 0) ? catDrawer.right : parent.left
      anchors.leftMargin: (catDrawer.width > 0) ? Style.space(8) : 0
      anchors.right: parent.right

      Column {
        anchors.centerIn: parent
        spacing: Style.space(8)
        visible: root.pageArticles.length === 0

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: (root.subscriptions || []).length === 0 ? "󰑫" : (root.isFetching ? "󰑐" : "󰄬")
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.title
          color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.3)
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: {
            if ((root.subscriptions || []).length === 0) return root.emptyCopy
            if (root.isFetching && root.items.length === 0) {
              return root.totalFeeds > 0
                ? ("Loading feeds… " + root.completedFeeds + " / " + root.totalFeeds)
                : "Loading feeds…"
            }
            if (root.searchQuery) return "No articles match \"" + root.searchQuery + "\""
            if (root.unreadOnly) return "All caught up! No unread articles"
            if (root.isFetching) {
              return root.totalFeeds > 0
                ? ("Loading feeds… " + root.completedFeeds + " / " + root.totalFeeds)
                : "Loading feeds…"
            }
            return "No articles in this category"
          }
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.body
          color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.5)
        }
      }

      ListView {
        id: articleListView
        anchors.fill: parent
        visible: root.pageArticles.length > 0
        model: root.pageArticles
        spacing: Style.space(2)
        clip: true

        delegate: ArticleRow {
          item: modelData
          isRead: Model.isRead(root.readSet, modelData)
          isSelected: index === root.selectedIndex
          categoryName: modelData.category || root.feedCategoryMap[modelData.feedUrl] || ""
          contentForeground: root.contentForeground
          contentFontFamily: root.contentFontFamily
          uiFont: root.uiFont

          onActivated: root.activateItem(modelData)
          onOpenExternal: root.openExternalItem(modelData)
          onToggleRead: root.toggleReadItem(modelData)
        }
      }
    }
  }

  // 4. Footer Pagination & Status
  Item {
    id: footerBar
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    height: Math.max(Style.space(22), root.uiFont.caption + Style.space(10))

    Text {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      anchors.right: paginationRow.visible ? paginationRow.left : parent.right
      anchors.rightMargin: Style.space(8)
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: {
        var start = root.effectivePage * root.itemsPerPage + 1
        var end = Math.min(root.totalFilteredCount, (root.effectivePage + 1) * root.itemsPerPage)
        if (root.isFetching && root.totalFeeds > 0) {
          if (root.totalFilteredCount === 0) {
            return "Loading feeds… " + root.completedFeeds + " / " + root.totalFeeds
          }
          return "Showing " + start + "-" + end + " of " + root.totalFilteredCount + " · Updating (" + root.completedFeeds + "/" + root.totalFeeds + ")"
        }
        if (root.totalFilteredCount === 0) return "0 articles"
        return "Showing " + start + "-" + end + " of " + root.totalFilteredCount
      }
      font.family: root.contentFontFamily
      font.pixelSize: root.uiFont.caption
      color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
    }

    Row {
      id: paginationRow
      visible: root.totalPages > 1
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(4)

      IconButton {
        width: Style.space(22)
        height: Style.space(22)
        icon: "󰅁"
        iconSize: root.uiFont.caption
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        active: root.effectivePage > 0
        opacity: active ? 1.0 : 0.3
        tip: active ? "Previous page" : ""
        onClicked: {
          root.currentPage = root.effectivePage - 1
          root.selectedIndex = 0
        }
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: (root.effectivePage + 1) + " / " + root.totalPages
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.caption
        font.bold: true
        color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.6)
      }

      IconButton {
        width: Style.space(22)
        height: Style.space(22)
        icon: "󰅂"
        iconSize: root.uiFont.caption
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        active: root.effectivePage < root.totalPages - 1
        opacity: active ? 1.0 : 0.3
        tip: active ? "Next page" : ""
        onClicked: {
          root.currentPage = root.effectivePage + 1
          root.selectedIndex = 0
        }
      }
    }
  }

  ArticleDetailView {
    id: articleDetailView
    anchors.fill: parent
    visible: root.articleOpen
    z: 2000
    item: root.openedArticle || ({})
    fullText: root.openedArticle ? (root.articleContentMap[Model.itemIdentity(root.openedArticle)] || "") : ""
    isFetchingFull: root.openedArticle && root.articleFetchIdentity === Model.itemIdentity(root.openedArticle) && root.articleFetchStatus === "loading"
    fetchStatus: root.openedArticle && root.articleFetchIdentity === Model.itemIdentity(root.openedArticle) ? root.articleFetchStatus : ""
    readerFontSize: root.readerFontSize
    readerLineHeight: root.readerLineHeight
    uiFont: root.uiFont
    zenMode: root.articleZenMode
    hasPrevUnread: root.prevUnreadArticle !== null
    hasNextUnread: root.nextUnreadArticle !== null
    isRead: Model.isRead(root.readSet, root.openedArticle)
    contentForeground: root.contentForeground
    contentFontFamily: root.contentFontFamily
    onBackRequested: root.closeArticle()
    onOpenExternalRequested: root.openExternalItem(root.openedArticle)
    onFetchFullRequested: root.fetchFullArticle(root.openedArticle)
    onZenModeChanged: root.articleZenMode = zenMode
    onReaderPreferencesChanged: function(fontSize, lineHeight) { root.updateReaderPreferences(fontSize, lineHeight) }
    onToggleReadRequested: root.toggleReadItem(root.openedArticle)
    onPrevUnreadRequested: root.openAdjacentUnread(-1)
    onNextUnreadRequested: root.openAdjacentUnread(1)
  }
}
