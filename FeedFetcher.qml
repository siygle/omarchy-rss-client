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

  // Fetches one feed URL in two phases: it first resolves the host with
  // `getent` and checks every address with isPublicHost, then fetches with
  // curl pinned (`--resolve`) to exactly those addresses, so curl performs no
  // DNS of its own. A host that fails to resolve or resolves to any
  // non-public address fails the fetch. An IP-literal host skips the resolve
  // phase (already validated, no DNS happens).
  component FeedWorker: Process {
    id: worker
    property var onDone: null
    property string phase: ""          // "resolve" | "fetch"
    property string fetchUrl: ""
    stdout: StdioCollector {
      id: outCollector
      waitForEnd: true
    }

    // A process that fails to start (e.g. a missing `getent`/`curl`) emits no
    // `exited`, so without this its slot would stay occupied and the batch
    // could never complete. Each launch arms this timer; `onStarted` clears
    // it. If it fires, the command never started and the slot is released.
    // Once started, the resolver's own `timeout` and curl's `--max-time`
    // guarantee a real exit, so this only needs to guard the start.
    property Timer startGuard: Timer {
      interval: 5000
      onTriggered: { if (worker.onDone) worker._finish(1, ""); worker.running = false }
    }

    onStarted: worker.startGuard.stop()

    function begin(url, doneCb) {
      worker.onDone = doneCb
      worker.fetchUrl = url
      var hp = Model.urlHostPort(url)
      if (!hp) { worker._finish(1, ""); return }
      if (hp.literal) {
        worker.phase = "fetch"
        worker.command = Model.feedFetchCommand(url)
      } else {
        worker.phase = "resolve"
        worker.command = Model.resolveCommand(hp.host)
      }
      worker.startGuard.restart()
      worker.running = true
    }

    function _finish(code, out) {
      worker.startGuard.stop()
      var done = worker.onDone
      worker.onDone = null
      worker.phase = ""
      if (typeof done === "function") done(null, { exitCode: code, rawOutput: out })
    }

    onExited: function(exitCode) {
      worker.startGuard.stop()
      if (worker.phase === "resolve") {
        var pin = Model.publicResolvePin(worker.fetchUrl, exitCode, outCollector.text)
        if (pin === "") { worker._finish(1, ""); return }
        worker.phase = "fetch"
        worker.command = Model.feedFetchCommand(worker.fetchUrl, pin)
        worker.startGuard.restart()
        worker.running = true
        return
      }
      worker._finish(exitCode, outCollector.text)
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
        if (!worker || !entry || !Model.isHttpsUrl(entry.url)) {
          done(null, { exitCode: 1, rawOutput: "" })
          return
        }
        worker.begin(entry.url, done)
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
    root.articleFetchIdentity = identity
    if (!Model.isHttpsUrl(url) || !Model.urlHostPort(url)) {
      root.pendingArticleFetch = null
      root.articleFetchStatus = "error"
      return
    }
    if (articleFetchProcess.running) {
      if (articleFetchProcess.currentIdentity === identity) return
      root.pendingArticleFetch = { identity: identity, url: url }
      root.articleFetchStatus = "loading"
      articleFetchProcess.running = false
      return
    }
    root.pendingArticleFetch = null
    root.articleFetchStatus = "loading"
    articleFetchProcess.currentIdentity = identity
    articleFetchProcess.redirectHops = 0
    root._startArticleUrl(url)
  }

  // Starts one article URL on articleFetchProcess, resolving its host first
  // (getent + isPublicHost) and pinning curl to the validated addresses, like
  // the feed workers. An IP-literal host fetches directly. Returns false when
  // the URL cannot be fetched at all.
  function _startArticleUrl(url) {
    var hp = Model.urlHostPort(url)
    if (!hp) return false
    articleFetchProcess.fetchUrl = url
    if (hp.literal) {
      articleFetchProcess.phase = "fetch"
      articleFetchProcess.command = Model.articleFetchCommand(url)
    } else {
      articleFetchProcess.phase = "resolve"
      articleFetchProcess.command = Model.resolveCommand(hp.host)
    }
    articleFetchProcess.startGuard.restart()
    articleFetchProcess.running = true
    return true
  }

  // Serve a queued article request, else leave the pane in error. Shared by
  // the normal exit path and the start-guard so a stalled or failed-to-start
  // fetch cannot leave the pane stuck on "loading".
  function _articleAdvanceOrFail() {
    if (root.pendingArticleFetch) {
      var nextReq = root.pendingArticleFetch
      root.pendingArticleFetch = null
      root.articleFetchIdentity = nextReq.identity
      root.articleFetchStatus = "loading"
      articleFetchProcess.currentIdentity = nextReq.identity
      articleFetchProcess.redirectHops = 0
      if (!root._startArticleUrl(nextReq.url)) {
        root.articleFetchStatus = "error"
        root.articleFetchIdentity = nextReq.identity
      }
      return
    }
    root.articleFetchStatus = "error"
    root.articleFetchIdentity = articleFetchProcess.currentIdentity
  }

  Process {
    id: articleFetchProcess
    property string currentIdentity: ""
    property string phase: ""          // "resolve" | "fetch"
    property string fetchUrl: ""
    // Validated redirect hops taken for the article now being fetched.
    property int redirectHops: 0
    stdout: StdioCollector { id: articleFetchStdout; waitForEnd: true }
    stderr: StdioCollector { id: articleFetchStderr; waitForEnd: true }

    // Releases the pane if a fetch fails to start (no `exited` is emitted), the
    // same guard the feed workers use. `onStarted` clears it; once started the
    // resolver `timeout` and curl `--max-time` guarantee a real exit.
    property Timer startGuard: Timer {
      interval: 5000
      onTriggered: {
        articleFetchProcess.phase = ""
        articleFetchProcess.running = false
        root._articleAdvanceOrFail()
      }
    }

    onStarted: articleFetchProcess.startGuard.stop()

    onExited: function(exitCode) {
      articleFetchProcess.startGuard.stop()
      if (root.pendingArticleFetch) {
        var nextReq = root.pendingArticleFetch
        root.pendingArticleFetch = null
        root.articleFetchIdentity = nextReq.identity
        root.articleFetchStatus = "loading"
        articleFetchProcess.currentIdentity = nextReq.identity
        articleFetchProcess.redirectHops = 0
        if (!root._startArticleUrl(nextReq.url)) {
          root.articleFetchStatus = "error"
          root.articleFetchIdentity = nextReq.identity
        }
        return
      }
      if (articleFetchProcess.phase === "resolve") {
        // Host resolved; pin curl to the validated public addresses, or fail.
        var pin = Model.publicResolvePin(articleFetchProcess.fetchUrl, exitCode, articleFetchStdout.text)
        if (pin === "") {
          root.articleFetchStatus = "error"
          root.articleFetchIdentity = articleFetchProcess.currentIdentity
          return
        }
        articleFetchProcess.phase = "fetch"
        articleFetchProcess.command = Model.articleFetchCommand(articleFetchProcess.fetchUrl, pin)
        articleFetchProcess.startGuard.restart()
        articleFetchProcess.running = true
        return
      }
      if (exitCode === 0) {
        // curl did not follow redirects; re-check and re-resolve the target as
        // a new bounded hop so no redirect reaches a private address.
        var split = Model.splitFetchedBody(articleFetchStdout.text)
        if (split.redirectUrl) {
          var hops = articleFetchProcess.redirectHops + 1
          if (Model.isHttpsUrl(split.redirectUrl) && hops <= Model.MAX_REDIRECT_HOPS && Model.urlHostPort(split.redirectUrl)) {
            articleFetchProcess.redirectHops = hops
            if (root._startArticleUrl(split.redirectUrl)) return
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
