import QtQuick
import Quickshell.Io
import "lib/model.mjs" as Model

Item {
  id: root
  visible: false

  property var getFeedUrls: function() { return [] }
  property bool isFetching: false
  property int totalFeeds: 0
  property int completedFeeds: 0
  property int failedFeeds: 0

  property var articleContentMap: ({})
  property var articleContentOrder: []
  property string articleFetchIdentity: ""
  property string articleFetchStatus: ""
  property var pendingArticleFetch: null
  property var _scheduler: null

  signal articlesUpdated(var nextArticles)
  signal batchFinished(var finalArticles)

  component FeedWorker: Process {
    id: worker
    property var onDone: null
    stdout: StdioCollector {
      id: outCollector
      waitForEnd: true
    }
    onExited: function(exitCode) {
      var done = worker.onDone
      worker.onDone = null
      if (typeof done === "function") {
        done(null, { exitCode: exitCode, rawOutput: outCollector.text })
      }
    }
  }

  FeedWorker { id: worker0 }
  FeedWorker { id: worker1 }
  FeedWorker { id: worker2 }
  FeedWorker { id: worker3 }

  function _ensureScheduler() {
    if (root._scheduler) return root._scheduler
    root._scheduler = Model.createFetchScheduler({
      maxConcurrent: Model.MAX_CONCURRENT_FETCHES,
      passEntry: true,
      getFeedUrls: function() {
        return typeof root.getFeedUrls === "function" ? (root.getFeedUrls() || []) : []
      },
      fetchFn: function(entry, done) {
        var pool = [worker0, worker1, worker2, worker3]
        var worker = null
        for (var i = 0; i < pool.length; i++) {
          if (!pool[i].running && !pool[i].onDone) {
            worker = pool[i]
            break
          }
        }
        var cmd = entry ? Model.feedFetchCommand(entry.url) : []
        if (!worker || !cmd.length) {
          done(null, { exitCode: 1, rawOutput: "" })
          return
        }
        worker.onDone = done
        worker.command = cmd
        worker.running = true
      },
      onProgress: function(status) {
        root.isFetching = status.isFetching
        root.totalFeeds = status.totalFeeds
        root.completedFeeds = status.completedFeeds
        root.failedFeeds = status.failedFeeds
      },
      onFeedPublished: function(_subUrl, updatedArticles) {
        root.articlesUpdated(updatedArticles)
      },
      onBatchComplete: function(finalArticles, status) {
        root.isFetching = status.isFetching
        root.totalFeeds = status.totalFeeds
        root.completedFeeds = status.completedFeeds
        root.failedFeeds = status.failedFeeds
        root.batchFinished(finalArticles)
      }
    })
    return root._scheduler
  }

  function startFetch(urls, currentItems, subscriptions, maxItemsPerFeed, retentionDays) {
    var scheduler = root._ensureScheduler()
    scheduler.setSubscriptions(subscriptions)
    scheduler.setLimits(maxItemsPerFeed, retentionDays)
    if (!urls || urls.length === 0) {
      scheduler.setArticles([])
      scheduler.start([])
      return
    }
    scheduler.setArticles(currentItems || [])
    scheduler.start(urls)
  }

  function fetchArticleContent(item) {
    var url = Model.activateUrl(item)
    var identity = Model.itemIdentity(item)
    if (!url || !identity) return
    var command = Model.articleFetchCommand(url)
    root.articleFetchIdentity = identity
    if (!command.length) {
      root.pendingArticleFetch = null
      root.articleFetchStatus = "error"
      return
    }
    if (articleFetchProcess.running) {
      if (articleFetchProcess.currentIdentity === identity) return
      root.pendingArticleFetch = { identity: identity, command: command }
      root.articleFetchStatus = "loading"
      articleFetchProcess.running = false
      return
    }
    root.pendingArticleFetch = null
    root.articleFetchStatus = "loading"
    articleFetchProcess.currentIdentity = identity
    articleFetchProcess.redirectHops = 0
    articleFetchProcess.command = command
    articleFetchProcess.running = true
  }

  Process {
    id: articleFetchProcess
    property string currentIdentity: ""
    // Validated redirect hops taken for the article now being fetched.
    property int redirectHops: 0
    stdout: StdioCollector { id: articleFetchStdout; waitForEnd: true }
    stderr: StdioCollector { id: articleFetchStderr; waitForEnd: true }
    onExited: function(exitCode) {
      if (root.pendingArticleFetch) {
        var nextReq = root.pendingArticleFetch
        root.pendingArticleFetch = null
        root.articleFetchIdentity = nextReq.identity
        root.articleFetchStatus = "loading"
        articleFetchProcess.currentIdentity = nextReq.identity
        articleFetchProcess.redirectHops = 0
        articleFetchProcess.command = nextReq.command
        articleFetchProcess.running = true
        return
      }
      if (exitCode === 0) {
        // curl did not follow redirects; re-check the target host and fetch it
        // as a new bounded hop so no redirect reaches a private address.
        var split = Model.splitFetchedBody(articleFetchStdout.text)
        if (split.redirectUrl) {
          var hops = articleFetchProcess.redirectHops + 1
          var redirectCmd = (Model.isHttpsUrl(split.redirectUrl) && hops <= Model.MAX_REDIRECT_HOPS)
            ? Model.articleFetchCommand(split.redirectUrl) : []
          if (redirectCmd.length) {
            articleFetchProcess.redirectHops = hops
            articleFetchProcess.command = redirectCmd
            articleFetchProcess.running = true
            return
          }
          root.articleFetchStatus = "error"
          root.articleFetchIdentity = articleFetchProcess.currentIdentity
          return
        }
        var text = Model.extractReadableText(split.body)
        if (text) {
          var updatedCache = Model.putArticleContent(
            root.articleContentMap,
            root.articleContentOrder,
            articleFetchProcess.currentIdentity,
            text
          )
          root.articleContentMap = updatedCache.map
          root.articleContentOrder = updatedCache.order
          root.articleFetchStatus = "success"
        } else {
          root.articleFetchStatus = "error"
        }
      } else {
        root.articleFetchStatus = "error"
      }
      root.articleFetchIdentity = articleFetchProcess.currentIdentity
    }
  }
}
