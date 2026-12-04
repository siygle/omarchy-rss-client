import { extractDomainTitle, isFeedTextResponse, isHttpsUrl, looksLikeHtml, MAX_REDIRECT_HOPS, splitFetchedBody } from "./url.mjs"
import { discoverFeedUrls, guessFeedUrls, MAX_DISCOVERED_FEEDS_PER_PAGE, parseFeed } from "./feed_parser.mjs"
import { mergeFeedArticles } from "./articles.mjs"

export var MAX_CONCURRENT_FETCHES = 4

export function fetchEntry(url, subscriptionUrl, discovered) {
  var u = String(url || "").trim()
  return {
    url: u,
    subscriptionUrl: String(subscriptionUrl || u).trim(),
    discovered: discovered === true
  }
}

// Returns the fetch entries to enqueue after `entry` answered with HTML.
// `visited` is a per-refresh map of every URL already queued or fetched and is
// updated in place. Discovered entries never discover again.
export function discoveryEntries(entry, candidateUrls, visited) {
  if (!entry || entry.discovered) return []
  var seen = visited || {}
  var subscriptionUrl = String(entry.subscriptionUrl || entry.url || "").trim()
  var list = candidateUrls || []
  var out = []
  for (var i = 0; i < list.length && out.length < MAX_DISCOVERED_FEEDS_PER_PAGE; i++) {
    var u = String(list[i] || "").trim()
    if (!isHttpsUrl(u) || seen[u]) continue
    seen[u] = true
    out.push(fetchEntry(u, subscriptionUrl, true))
  }
  return out
}

// Unified bounded feed-fetch scheduler used by both QML and unit tests.
// Supports both raw HTTP responses (`{ exitCode, rawOutput }` with one-hop
// HTML feed discovery per ADR 0009) and pre-parsed results (`{ ok, items }`).
export function createFetchScheduler(options) {
  var opts = options || {}
  var maxConcurrent = Math.max(1, Math.min(16, Number(opts.maxConcurrent) || MAX_CONCURRENT_FETCHES))
  var fetchFn = typeof opts.fetchFn === "function" ? opts.fetchFn : null
  var onFeedPublished = typeof opts.onFeedPublished === "function" ? opts.onFeedPublished : null
  var onProgress = typeof opts.onProgress === "function" ? opts.onProgress : null
  var onBatchComplete = typeof opts.onBatchComplete === "function" ? opts.onBatchComplete : null

  var queue = []
  var activeWorkers = {}
  var nextWorkerSeq = 0
  var fetchVisited = {}
  var resolvedSubscriptions = {}
  var totalFeeds = 0
  var completedFeeds = 0
  var failedFeeds = 0
  var isFetching = false
  var refreshPending = false
  var articles = (opts.initialArticles || []).slice()
  var subscriptions = opts.subscriptions || []
  var maxItemsPerFeed = opts.maxItemsPerFeed
  var retentionDays = opts.retentionDays

  function subscriptionMap() {
    var map = {}
    for (var i = 0; i < subscriptions.length; i++) {
      if (subscriptions[i] && subscriptions[i].url) map[subscriptions[i].url] = subscriptions[i]
    }
    return map
  }

  function getStatus() {
    return {
      isFetching: isFetching,
      refreshPending: refreshPending,
      totalFeeds: totalFeeds,
      completedFeeds: completedFeeds,
      failedFeeds: failedFeeds,
      queuedFeeds: queue.length,
      activeFetches: Object.keys(activeWorkers).length,
      articles: articles
    }
  }

  function finishBatchIfIdle() {
    if (Object.keys(activeWorkers).length === 0 && queue.length === 0) {
      isFetching = false
      if (onBatchComplete) onBatchComplete(articles, getStatus())
      if (refreshPending) {
        refreshPending = false
        start(opts.getFeedUrls ? opts.getFeedUrls() : [])
      }
      return true
    }
    return false
  }

  function publishIncoming(subUrl, incomingItems) {
    resolvedSubscriptions[subUrl] = true
    articles = mergeFeedArticles(
      articles,
      incomingItems,
      subUrl,
      maxItemsPerFeed,
      retentionDays,
      subscriptions
    )
    if (onFeedPublished) {
      onFeedPublished(subUrl, articles, getStatus())
    }
  }

  function handleFetchResult(entry, err, result) {
    var subUrl = entry ? entry.subscriptionUrl : ""
    if (entry && entry.discovered && resolvedSubscriptions[subUrl]) {
      // Another discovered candidate for this subscription already succeeded.
      completedFeeds++
      return
    }

    if (err || !result) {
      failedFeeds++
      completedFeeds++
      return
    }

    // Raw curl stdout mode (used in production by FeedFetcher.qml)
    if (result.rawOutput !== undefined || result.exitCode !== undefined) {
      if (result.exitCode === 0 && result.rawOutput) {
        var split = splitFetchedBody(result.rawOutput)
        var body = split.body
        if (split.redirectUrl) {
          // curl did not follow the redirect. Re-check the target host and
          // fetch it as a new bounded hop; a private or over-budget target
          // ends here instead of being reached.
          var target = split.redirectUrl
          var hops = (entry.redirectHops || 0) + 1
          if (isHttpsUrl(target) && hops <= MAX_REDIRECT_HOPS && !fetchVisited[target]) {
            fetchVisited[target] = true
            var redirectEntry = fetchEntry(target, subUrl, entry.discovered)
            redirectEntry.redirectHops = hops
            queue.push(redirectEntry)
            totalFeeds += 1
          } else {
            failedFeeds++
          }
          completedFeeds++
          return
        }
        if (isFeedTextResponse(split.contentType, body)) {
          var parsed = parseFeed(body, maxItemsPerFeed)
          if (parsed.ok && parsed.items && parsed.items.length) {
            var subMap = subscriptionMap()
            var sub = subMap[subUrl] || {}
            var subCat = sub.category || ""
            var subCatPath = sub.categoryPath || (subCat ? [subCat] : [])
            var feedTitle = parsed.feedName || sub.title || extractDomainTitle(subUrl)
            var nowMs = Date.now()
            var incoming = []
            for (var j = 0; j < parsed.items.length; j++) {
              var it = parsed.items[j]
              it.feedUrl = subUrl
              it.subscriptionUrl = subUrl
              it.feedName = feedTitle
              it.feedTitle = feedTitle
              it.category = subCat
              it.categoryPath = subCatPath
              if (it.pubDateMs === undefined || it.pubDateMs === null) {
                it.fetchedAtMs = nowMs
              }
              incoming.push(it)
            }
            publishIncoming(subUrl, incoming)
          } else if (!parsed.ok && !entry.discovered && looksLikeHtml(body)) {
            var discovered = discoverFeedUrls(body, entry.url)
            if (!discovered || discovered.length === 0) {
              discovered = guessFeedUrls(entry.url)
            }
            var nextEntries = discoveryEntries(entry, discovered, fetchVisited)
            if (nextEntries.length > 0) {
              queue = queue.concat(nextEntries)
              totalFeeds += nextEntries.length
            } else {
              failedFeeds++
            }
          } else if (!parsed.ok) {
            // Discovered candidates that answer with HTML end here: no second hop.
            failedFeeds++
          }
        } else {
          failedFeeds++
        }
      } else {
        failedFeeds++
      }
      completedFeeds++
      return
    }

    // Pre-parsed result mode (`{ ok, items }`)
    if (!result.ok) {
      failedFeeds++
      completedFeeds++
      return
    }

    completedFeeds++
    publishIncoming(subUrl, result.items || [])
  }

  function pump() {
    while (Object.keys(activeWorkers).length < maxConcurrent && queue.length > 0) {
      var entry = queue.shift()
      if (entry && entry.discovered && resolvedSubscriptions[entry.subscriptionUrl]) {
        completedFeeds++
        if (onProgress) onProgress(getStatus())
        continue
      }

      var targetUrl = entry ? entry.url : ""
      if (!isHttpsUrl(targetUrl)) {
        completedFeeds++
        failedFeeds++
        if (onProgress) onProgress(getStatus())
        continue
      }

      var workerId = "w_" + (++nextWorkerSeq)
      activeWorkers[workerId] = entry

      if (onProgress) onProgress(getStatus())

      if (fetchFn) {
        (function(wId, currentEntry) {
          var arg = opts.passEntry ? currentEntry : currentEntry.url
          fetchFn(arg, function(err, result) {
            if (!activeWorkers[wId]) return
            delete activeWorkers[wId]
            handleFetchResult(currentEntry, err, result)
            if (onProgress) onProgress(getStatus())
            if (!finishBatchIfIdle()) {
              pump()
            }
          })
        })(workerId, entry)
      }
    }

    finishBatchIfIdle()
  }

  function start(urls) {
    if (isFetching) {
      refreshPending = true
      return
    }

    var list = urls || []
    var initialQueue = []
    var seen = {}
    for (var i = 0; i < list.length; i++) {
      var u = String(list[i] || "").trim()
      if (isHttpsUrl(u) && !seen[u]) {
        seen[u] = true
        initialQueue.push(fetchEntry(u, u, false))
      }
    }

    fetchVisited = seen
    resolvedSubscriptions = {}

    if (initialQueue.length === 0) {
      isFetching = false
      refreshPending = false
      totalFeeds = 0
      completedFeeds = 0
      failedFeeds = 0
      queue = []
      if (onBatchComplete) onBatchComplete(articles, getStatus())
      return
    }

    queue = initialQueue
    totalFeeds = initialQueue.length
    completedFeeds = 0
    failedFeeds = 0
    isFetching = true
    refreshPending = false

    if (onProgress) onProgress(getStatus())
    pump()
  }

  function setSubscriptions(subs) {
    subscriptions = subs || []
  }

  function setArticles(arts) {
    articles = arts || []
  }

  function setLimits(nextMaxItemsPerFeed, nextRetentionDays) {
    maxItemsPerFeed = nextMaxItemsPerFeed
    retentionDays = nextRetentionDays
  }

  return {
    start: start,
    getStatus: getStatus,
    setSubscriptions: setSubscriptions,
    setArticles: setArticles,
    setLimits: setLimits,
    MAX_CONCURRENT: maxConcurrent
  }
}
