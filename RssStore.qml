import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "lib/model.mjs" as Model

Item {
  id: root
  visible: false

  property var hostWidget: null
  property var bar: hostWidget ? hostWidget.bar : null
  property string moduleName: hostWidget ? hostWidget.moduleName : "io.github.siygle.omarchy-rss-client"
  property var settings: hostWidget ? hostWidget.settings : ({})

  signal closePanelRequested()

  readonly property var legacySettings: {
    var fromLayout = Model.entryFromLayout(root.bar && root.bar.layoutConfig, [
      "io.github.siygle.omarchy-rss-client",
      "io.github.sanjyay.rss-reeder",
      "io.github.sanjyay.rssreeder",
      "io.github.rafaelvzago.rss"
    ])
    return fromLayout || ({})
  }

  function getSetting(key, fallback) {
    var val = root.hostWidget && typeof root.hostWidget.setting === "function"
      ? root.hostWidget.setting(key, undefined)
      : (root.settings ? root.settings[key] : undefined)
    if (val !== undefined && val !== null) return val
    if (root.legacySettings && root.legacySettings[key] !== undefined && root.legacySettings[key] !== null) {
      return root.legacySettings[key]
    }
    return fallback
  }

  readonly property var subscriptions: Model.normalizeSubscriptions(getSetting("subscriptions", ""), getSetting("feedUrls", ""))
  readonly property var feedUrls: {
    var urls = []
    for (var i = 0; i < subscriptions.length; i++) {
      if (subscriptions[i].enabled !== false) urls.push(subscriptions[i].url)
    }
    return urls
  }
  readonly property var categories: Model.extractCategories(subscriptions, root.items, root.readSet)
  readonly property var feedCategoryMap: {
    var map = {}
    for (var i = 0; i < subscriptions.length; i++) {
      map[subscriptions[i].url] = subscriptions[i].category || ""
    }
    return map
  }
  readonly property int maxItemsPerFeed: {
    var raw = getSetting("maxItemsPerFeed", null)
    if (raw === undefined || raw === null || raw === "")
      return Model.maxItemsPerFeed(getSetting("recentListSize", 10))
    return Model.maxItemsPerFeed(raw)
  }
  readonly property int pollIntervalMinutes: Model.pollIntervalMinutes(getSetting("pollIntervalMinutes", 15))
  readonly property int itemsPerPage: Model.pageSize(getSetting("itemsPerPage", 10))
  readonly property int retentionDays: Model.normalizeRetentionDays(getSetting("retentionDays", getSetting("feedRetentionDays", 30)))
  readonly property bool unreadOnlyDefault: getSetting("unreadOnlyDefault", false) === true
  readonly property int uiFontSize: Model.uiFontSize(getSetting("uiFontSize", Style.font.body), Style.font.body)
  readonly property var uiFont: Model.uiFontMetrics(root.uiFontSize)
  readonly property int readerFontSize: Model.readerFontSize(getSetting("readerFontSize", 16))
  readonly property real readerLineHeight: Model.readerLineHeight(getSetting("readerLineHeight", 1.3))
  readonly property string aiProvider: Model.aiProvider(getSetting("aiProvider", "claude"))
  readonly property string aiLanguage: Model.aiLanguage(getSetting("aiLanguage", "auto"))
  readonly property string aiModel: Model.aiModel(getSetting("aiModel", ""))
  readonly property bool aiAutoMarkRead: getSetting("aiAutoMarkRead", false) === true
  readonly property string barSection: {
    var fromLayout = Model.sectionFromLayout(root.bar && root.bar.layoutConfig, root.moduleName)
    if (fromLayout) return fromLayout
    var legacyFromLayout = Model.sectionFromLayout(root.bar && root.bar.layoutConfig, "io.github.sanjyay.rss-reeder")
    if (legacyFromLayout) return legacyFromLayout
    legacyFromLayout = Model.sectionFromLayout(root.bar && root.bar.layoutConfig, "io.github.rafaelvzago.rss")
    if (legacyFromLayout) return legacyFromLayout
    return Model.barSection(getSetting("barSection", "right"))
  }
  readonly property string emptyCopy: Model.emptyPanelCopy(root.feedUrls)
  readonly property var settingsReadSet: Model.readIdentities(getSetting("readIdentities", ""))

  property var localReadSet: []
  readonly property var readSet: root.localReadSet || []
  readonly property int badgeCount: Model.unreadCount(root.items, root.readSet)
  readonly property string statePath: (Quickshell.env("HOME") || "") + "/.local/share/omarchy-rss-client/state.json"

  property var items: []
  property string fetchedFeedUrlsKey: ""
  property bool stateReady: false

  readonly property alias isFetching: fetcher.isFetching
  readonly property alias totalFeeds: fetcher.totalFeeds
  readonly property alias completedFeeds: fetcher.completedFeeds
  readonly property alias failedFeeds: fetcher.failedFeeds
  readonly property alias articleContentMap: fetcher.articleContentMap
  readonly property alias articleFetchIdentity: fetcher.articleFetchIdentity
  readonly property alias articleFetchStatus: fetcher.articleFetchStatus
  readonly property alias lastImportResult: opmlService.lastImportResult
  readonly property alias shareStatus: opmlService.lastImportMessage
  readonly property alias isSummarizing: aiSummaryService.isGenerating
  readonly property alias summaryText: aiSummaryService.summaryText
  readonly property alias summaryError: aiSummaryService.summaryError
  readonly property alias summaryMeta: aiSummaryService.summaryMeta
  readonly property alias summaryArticles: aiSummaryService.summaryArticles

  function persistSettings(values) {
    var current = root.hostWidget ? root.hostWidget.settings : root.settings
    var entry = { id: root.moduleName }
    for (var existing in current) if (existing !== "id") entry[existing] = current[existing]
    for (var key in values) entry[key] = values[key]
    if (root.hostWidget) root.hostWidget.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
  }

  function persistState() {
    if (!root.stateReady) return
    stateFile.setText(Model.serializeState(root.items, root.readSet) + "\n")
  }

  function applyRetentionCleanup() {
    if (!root.items || !root.items.length) return
    var pruned = Model.pruneArticlesByRetention(root.items, root.retentionDays)
    if (pruned.length !== root.items.length) {
      root.items = pruned
      persistState()
    }
  }

  function applyLocalRead(next) {
    root.localReadSet = Model.pruneReadIdentities(next, root.items)
    persistState()
  }

  function markItemRead(item) {
    applyLocalRead(Model.markRead(root.readSet, item))
  }

  function markItemsRead(targetItems) {
    applyLocalRead(Model.markAllRead(root.readSet, targetItems))
  }

  function toggleReadItem(item) {
    if (!item) return
    if (Model.isRead(root.readSet, item)) {
      var next = []
      var id = Model.itemIdentity(item)
      for (var i = 0; i < root.readSet.length; i++) {
        if (root.readSet[i] !== id) next.push(root.readSet[i])
      }
      applyLocalRead(next)
    } else {
      markItemRead(item)
    }
  }

  function updateSubscriptions(subs) {
    var normalized = Model.normalizeSubscriptions(subs)
    var feedList = []
    for (var i = 0; i < normalized.length; i++) {
      if (normalized[i].enabled !== false) feedList.push(normalized[i].url)
    }
    var prunedItems = Model.pruneArticlesBySubscriptions(root.items, normalized)
    if (prunedItems.length !== root.items.length) {
      root.items = prunedItems
      persistState()
    }
    persistSettings({
      subscriptions: Model.serializeSubscriptions(normalized),
      feedUrls: Model.serializeFeedUrls(feedList)
    })
    fetchFeed()
    return normalized.length
  }

  function saveConfig(subs, minutes, perFeed, perPage, section, defaultUnreadOnly, retention) {
    var normalized = Model.normalizeSubscriptions(subs !== undefined ? subs : root.subscriptions)
    var feedList = []
    for (var i = 0; i < normalized.length; i++) {
      if (normalized[i].enabled !== false) feedList.push(normalized[i].url)
    }
    var prevMaxPerFeed = root.maxItemsPerFeed
    var prevSection = root.barSection
    var prevUrlsKey = (root.feedUrls || []).join("\n")

    var nextMaxPerFeed = Model.maxItemsPerFeed(perFeed)
    var nextSection = Model.barSection(section)
    var retDays = Model.normalizeRetentionDays(retention !== undefined ? retention : root.retentionDays)
    persistSettings({
      subscriptions: Model.serializeSubscriptions(normalized),
      feedUrls: Model.serializeFeedUrls(feedList),
      pollIntervalMinutes: Model.pollIntervalMinutes(minutes),
      maxItemsPerFeed: nextMaxPerFeed,
      itemsPerPage: Model.pageSize(perPage),
      barSection: nextSection,
      unreadOnlyDefault: defaultUnreadOnly === true,
      retentionDays: retDays
    })
    if (nextSection !== prevSection && root.bar && typeof root.bar.run === "function") {
      root.bar.run("omarchy bar move " + root.moduleName + " --section " + nextSection)
    }
    applyRetentionCleanup()
    if (feedList.join("\n") !== prevUrlsKey || nextMaxPerFeed > prevMaxPerFeed) {
      fetchFeed()
    }
  }

  function updateUiFontSize(size) {
    persistSettings({
      uiFontSize: Model.uiFontSize(size, Style.font.body)
    })
  }

  function updateReaderPreferences(fontSize, lineHeight) {
    persistSettings({
      readerFontSize: Model.readerFontSize(fontSize),
      readerLineHeight: Model.readerLineHeight(lineHeight)
    })
  }

  function updateAiPreferences(provider, language, modelName) {
    persistSettings({
      aiProvider: Model.aiProvider(provider),
      aiLanguage: Model.aiLanguage(language),
      aiModel: Model.aiModel(modelName)
    })
  }

  function updateAiAutoMarkRead(enabled) {
    persistSettings({
      aiAutoMarkRead: enabled === true
    })
  }

  function openArticleExternallyInPlace(item) {
    var url = Model.activateUrl(item)
    if (!url) return
    Qt.openUrlExternally(url)
    markItemRead(item)
  }

  function summarizeArticles(targetArticles, scopeLabel, totalMatched) {
    aiSummaryService.summarize(targetArticles, scopeLabel, totalMatched)
  }

  function cancelSummary() {
    aiSummaryService.cancel()
  }

  function clearSummary() {
    aiSummaryService.clearSummary()
  }

  function fetchFeed() {
    var urls = root.feedUrls || []
    root.fetchedFeedUrlsKey = urls.join("\n")
    if (urls.length === 0) {
      root.items = []
    }
    fetcher.startFetch(urls, root.items, root.subscriptions, root.maxItemsPerFeed, root.retentionDays)
  }

  function fetchArticleContent(item) {
    fetcher.fetchArticleContent(item)
  }

  function activateItem(item) {
    var url = Model.activateUrl(item)
    if (!url) return
    Qt.openUrlExternally(url)
    markItemRead(item)
    root.closePanelRequested()
  }

  function requestOpmlFileImport() {
    opmlService.requestImport()
  }

  function requestOpmlFileExport() {
    opmlService.requestExport()
  }

  function clearImportMessage() {
    opmlService.clearStatus()
  }

  // feedUrls is rebuilt on settings writes (e.g. changing font size), so only
  // refetch when the actual URL list differs.
  onFeedUrlsChanged: {
    if (!root.stateReady) return
    if ((root.feedUrls || []).join("\n") === root.fetchedFeedUrlsKey) return
    fetchFeed()
  }
  onRetentionDaysChanged: applyRetentionCleanup()

  Component.onCompleted: mkdirProcess.running = true

  Timer {
    id: persistDebounceTimer
    interval: 1000
    repeat: false
    onTriggered: root.persistState()
  }

  Timer {
    interval: root.pollIntervalMinutes * 60 * 1000
    repeat: true
    running: root.feedUrls && root.feedUrls.length > 0
    onTriggered: root.fetchFeed()
  }

  FeedFetcher {
    id: fetcher
    getFeedUrls: function() { return root.feedUrls || [] }
    onArticlesUpdated: function(nextArticles) {
      root.items = nextArticles
      persistDebounceTimer.restart()
    }
    onBatchFinished: function(finalArticles) {
      root.items = finalArticles
      persistDebounceTimer.stop()
      root.persistState()
    }
  }

  OpmlService {
    id: opmlService
    subscriptions: root.subscriptions
    onImportSucceeded: function(newSubscriptions, newFeeds) {
      root.persistSettings({
        subscriptions: Model.serializeSubscriptions(newSubscriptions),
        feedUrls: Model.serializeFeedUrls(newFeeds)
      })
      root.fetchFeed()
    }
  }

  AiSummaryService {
    id: aiSummaryService
    provider: root.aiProvider
    language: root.aiLanguage
    modelName: root.aiModel
    articleContentMap: root.articleContentMap
    onSummarySucceeded: function(summarizedArticles) {
      if (root.aiAutoMarkRead && summarizedArticles && summarizedArticles.length > 0) {
        root.markItemsRead(summarizedArticles)
      }
    }
  }

  Process {
    id: mkdirProcess
    command: [
      "sh", "-c",
      "mkdir -p \"$HOME/.local/share/omarchy-rss-client\"; if [ ! -f \"$HOME/.local/share/omarchy-rss-client/state.json\" ]; then if [ -f \"$HOME/.local/share/omarchy-rss-reeder/state.json\" ]; then cp \"$HOME/.local/share/omarchy-rss-reeder/state.json\" \"$HOME/.local/share/omarchy-rss-client/state.json\"; elif [ -f \"$HOME/.local/share/omarchy-rss-plugin/state.json\" ]; then cp \"$HOME/.local/share/omarchy-rss-plugin/state.json\" \"$HOME/.local/share/omarchy-rss-client/state.json\"; fi; fi"
    ]
    onExited: {
      if (stateFile.path !== root.statePath) stateFile.path = root.statePath
      else stateFile.reload()
    }
  }

  FileView {
    id: stateFile
    path: ""
    watchChanges: false
    atomicWrites: true
    printErrors: false
    onLoaded: {
      var firstLoad = !root.stateReady
      var parsed = Model.parseState(text())
      var initialReads = (parsed.readIdentities && parsed.readIdentities.length)
        ? parsed.readIdentities
        : (root.settingsReadSet || [])
      if (parsed.items && parsed.items.length) {
        var pruned = Model.pruneArticlesByRetention(parsed.items, root.retentionDays)
        root.items = Model.enrichArticles(pruned, root.subscriptions)
      } else {
        root.items = []
      }
      root.localReadSet = Model.pruneReadIdentities(initialReads, root.items)
      root.stateReady = true
      if (firstLoad) root.fetchFeed()
    }
    onLoadFailed: {
      var firstLoad = !root.stateReady
      root.stateReady = true
      root.localReadSet = Model.pruneReadIdentities(root.settingsReadSet || [], root.items)
      if (firstLoad) root.fetchFeed()
    }
  }
}
