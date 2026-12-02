import { DEFAULT_RETENTION_DAYS, maxItemsPerFeed, normalizeRetentionDays } from "./settings.mjs"
import { extractDomainTitle, feedUrls, serializeFeedUrls } from "./url.mjs"
import { boundedArticle, MAX_ARTICLE_IDENTITY_LENGTH, parsePubDate, recentList } from "./feed_parser.mjs"
import { normalizeSubscriptions } from "./opml.mjs"

export var MAX_TOTAL_ARTICLES = 5000
export var MAX_READ_IDENTITIES = 5000
export var MAX_CACHED_ARTICLES = 20

export function itemIdentity(item) {
  if (!item) return ""
  if (typeof item === "string") return item.trim()
  return String(item.identity || item.guid || item.id || item.link || "").trim()
}

export function readIdentities(value) {
  return feedUrls(value)
}

export function serializeReadIdentities(ids) {
  return serializeFeedUrls(ids)
}

// Read sets grow with every article marked read, and isRead runs for every
// row, badge, and category count. A lookup map built once per read-set array
// keeps each check constant-time instead of a scan of the whole set.
var readLookupCache = { list: null, length: -1, map: null }

function readLookup(readSet) {
  var list = readSet || []
  if (readLookupCache.list === list && readLookupCache.length === list.length) return readLookupCache.map
  var map = {}
  for (var i = 0; i < list.length; i++) map["#" + String(list[i]).trim()] = true
  readLookupCache = { list: list, length: list.length, map: map }
  return map
}

export function isRead(readSet, item) {
  var id = itemIdentity(item)
  if (!id) return false
  return readLookup(readSet)["#" + id] === true
}

export function markRead(readSet, item) {
  var id = itemIdentity(item)
  var next = readIdentities(serializeReadIdentities(readSet))
  if (!id) return next
  for (var i = 0; i < next.length; i++) {
    if (next[i] === id) return next
  }
  next.push(id)
  return next
}

export function markAllRead(readSet, items) {
  var next = readIdentities(serializeReadIdentities(readSet))
  var seen = {}
  for (var s = 0; s < next.length; s++) seen["#" + next[s]] = true
  var list = items || []
  for (var i = 0; i < list.length; i++) {
    var id = itemIdentity(list[i])
    if (!id || seen["#" + id]) continue
    seen["#" + id] = true
    next.push(id)
  }
  return next
}

export function tabItems(items, readSet, tab) {
  var list = items || []
  var wantRead = tab === "read"
  var out = []
  for (var i = 0; i < list.length; i++) {
    if (isRead(readSet, list[i]) === wantRead) out.push(list[i])
  }
  return out
}

export function unreadCount(items, readSet) {
  return tabItems(items, readSet, "new").length
}

export function pruneReadIdentities(readSet, items, maxCount) {
  var list = readIdentities(serializeReadIdentities(readSet))
  var limit = (typeof maxCount === "number" && isFinite(maxCount) && maxCount > 0)
    ? Math.floor(maxCount)
    : MAX_READ_IDENTITIES
  // Deduplicate keeping the last occurrence so recency order is preserved.
  var seen = {}
  var deduped = []
  for (var i = list.length - 1; i >= 0; i--) {
    var id = list[i]
    var key = "#" + id
    if (!id || seen[key]) continue
    seen[key] = true
    deduped.push(id)
  }
  deduped.reverse()
  if (deduped.length <= limit) return deduped

  // Always preserve read flags for articles still in the current list, then
  // fill remaining capacity with the most recently marked identities.
  var activeSet = {}
  var arts = items || []
  for (var a = 0; a < arts.length; a++) {
    var aid = itemIdentity(arts[a])
    if (aid) activeSet["#" + aid] = true
  }
  var keptActive = []
  var keptRecent = []
  for (var j = 0; j < deduped.length; j++) {
    var cur = deduped[j]
    if (activeSet["#" + cur]) keptActive.push(cur)
    else keptRecent.push(cur)
  }
  var remaining = Math.max(0, limit - keptActive.length)
  var tailRecent = remaining > 0 ? keptRecent.slice(keptRecent.length - remaining) : []
  return tailRecent.concat(keptActive)
}

export function putArticleContent(cacheMap, cacheOrder, identity, text, maxEntries) {
  var limit = (typeof maxEntries === "number" && isFinite(maxEntries) && maxEntries > 0)
    ? Math.floor(maxEntries)
    : MAX_CACHED_ARTICLES
  var id = String(identity || "").trim()
  var nextMap = {}
  var srcMap = cacheMap || {}
  for (var k in srcMap) {
    if (Object.prototype.hasOwnProperty.call(srcMap, k)) nextMap[k] = srcMap[k]
  }
  var nextOrder = Array.isArray(cacheOrder) ? cacheOrder.slice() : Object.keys(nextMap)
  if (!id) return { map: nextMap, order: nextOrder }

  var filteredOrder = []
  for (var i = 0; i < nextOrder.length; i++) {
    if (nextOrder[i] !== id && Object.prototype.hasOwnProperty.call(nextMap, nextOrder[i])) {
      filteredOrder.push(nextOrder[i])
    }
  }
  nextMap[id] = String(text || "")
  filteredOrder.push(id)

  while (filteredOrder.length > limit) {
    var evicted = filteredOrder.shift()
    delete nextMap[evicted]
  }
  return { map: nextMap, order: filteredOrder }
}

// Also applies the article bounds to state saved before they existed.
export function uniqueItems(items) {
  var list = recentList(items || [], (items && items.length) || 1)
  var seen = {}
  var out = []
  for (var i = 0; i < list.length && out.length < MAX_TOTAL_ARTICLES; i++) {
    var id = itemIdentity(list[i])
    if (!id || id.length > MAX_ARTICLE_IDENTITY_LENGTH || seen["#" + id]) continue
    seen["#" + id] = true
    out.push(list[i] && typeof list[i] === "object" ? boundedArticle(list[i]) : list[i])
  }
  return out
}

export function serializeState(items, readSet) {
  var boundedItems = uniqueItems(items || [])
  return JSON.stringify({
    version: 1,
    items: boundedItems,
    readIdentities: pruneReadIdentities(readSet, boundedItems)
  })
}

export function parseState(text) {
  var empty = { items: [], readIdentities: [] }
  if (!text) return empty
  try {
    var data = JSON.parse(String(text))
    if (!data || typeof data !== "object") return empty
    var items = uniqueItems(data.items || [])
    return {
      items: items,
      readIdentities: pruneReadIdentities(data.readIdentities, items)
    }
  } catch (e) {
    return empty
  }
}

export function filterItems(items, query) {
  var needle = String(query || "").trim().toLowerCase()
  var list = items || []
  if (!needle) return list
  var out = []
  for (var i = 0; i < list.length; i++) {
    var item = list[i] || {}
    var hay = [item.title, item.excerpt, item.feedName, item.link, item.identity].join(" ").toLowerCase()
    if (hay.indexOf(needle) !== -1) out.push(item)
  }
  return out
}

export function pruneArticlesByRetention(items, retentionDays, nowMs) {
  var list = items || []
  var days = normalizeRetentionDays(retentionDays, DEFAULT_RETENTION_DAYS)
  var now = (typeof nowMs === "number" && isFinite(nowMs) && nowMs > 0) ? nowMs : Date.now()
  var retentionMs = days * 24 * 60 * 60 * 1000
  var cutoffMs = now - retentionMs

  var out = []
  for (var i = 0; i < list.length; i++) {
    var a = list[i]
    if (!a) continue
    var ts = a.pubDateMs
    if (ts === undefined || ts === null || !isFinite(ts) || ts <= 0) {
      if (a.pubDate) ts = parsePubDate(a.pubDate)
    }
    if (ts === undefined || ts === null || !isFinite(ts) || ts <= 0) {
      if (a.fetchedAtMs && isFinite(a.fetchedAtMs) && a.fetchedAtMs > 0) {
        ts = a.fetchedAtMs
      } else {
        ts = now
      }
    }

    if (ts >= cutoffMs) {
      out.push(a)
    }
  }
  return out
}

export function pruneArticlesBySubscriptions(articles, subscriptions) {
  var subs = normalizeSubscriptions(subscriptions)
  var allowedMap = {}
  for (var i = 0; i < subs.length; i++) {
    allowedMap[subs[i].url] = true
  }
  var list = articles || []
  var out = []
  for (var a = 0; a < list.length; a++) {
    var item = list[a]
    if (!item) continue
    var fUrl = item.feedUrl || item.subscriptionUrl || ""
    if (!fUrl || allowedMap[fUrl]) {
      out.push(item)
    }
  }
  return out
}

export function matchCategory(article, selectedCategory) {
  if (!selectedCategory || String(selectedCategory).trim().toLowerCase() === "all") return true
  if (!article) return false
  var target = String(selectedCategory).trim().toLowerCase()

  var cat = String(article.category || "").trim().toLowerCase()
  if (cat && cat === target) return true

  var path = article.categoryPath
  if (Array.isArray(path)) {
    for (var i = 0; i < path.length; i++) {
      if (String(path[i] || "").trim().toLowerCase() === target) return true
    }
  }

  return false
}

export function enrichArticles(articles, subscriptions) {
  var list = articles || []
  var subs = normalizeSubscriptions(subscriptions)
  var subMap = {}
  for (var s = 0; s < subs.length; s++) {
    subMap[subs[s].url] = subs[s]
  }

  var out = []
  for (var i = 0; i < list.length; i++) {
    var a = list[i]
    if (!a) continue
    var feedUrl = String(a.feedUrl || a.subscriptionUrl || "").trim()
    var sub = feedUrl ? subMap[feedUrl] : null
    var cat = a.category || (sub ? sub.category : "") || ""
    var catPath = (a.categoryPath && a.categoryPath.length)
      ? a.categoryPath
      : ((sub && sub.categoryPath && sub.categoryPath.length) ? sub.categoryPath : (cat ? [cat] : []))
    var feedName = a.feedName || (sub ? sub.title : "") || extractDomainTitle(feedUrl || a.link)

    var enriched = {
      identity: a.identity || a.link || "",
      link: a.link || "",
      title: a.title || "",
      excerpt: a.excerpt || "",
      feedName: feedName,
      feedTitle: feedName,
      feedUrl: feedUrl || (sub ? sub.url : ""),
      subscriptionUrl: feedUrl || (sub ? sub.url : ""),
      category: cat,
      categoryPath: catPath,
      pubDateMs: a.pubDateMs
    }
    if (a.author) {
      enriched.author = String(a.author).trim()
    }
    if (a.fetchedAtMs !== undefined && a.fetchedAtMs !== null && isFinite(a.fetchedAtMs) && a.fetchedAtMs > 0) {
      enriched.fetchedAtMs = a.fetchedAtMs
    }
    out.push(enriched)
  }

  return out
}

export function mergeFeeds(feedItemLists, perFeedMax) {
  var cap = maxItemsPerFeed(perFeedMax)
  var mixed = []
  var lists = feedItemLists || []
  for (var i = 0; i < lists.length; i++) {
    var capped = recentList(lists[i], cap)
    for (var j = 0; j < capped.length; j++) mixed.push(capped[j])
  }
  return recentList(mixed, mixed.length || 1)
}

export function mergeFeedArticles(existingArticles, incomingArticles, feedUrl, maxPerFeed, retentionDays, subscriptions) {
  var existing = existingArticles || []
  var incoming = incomingArticles || []
  var targetUrl = String(feedUrl || "").trim()

  // Cap incoming items for this feed
  var perFeedCap = maxItemsPerFeed(maxPerFeed)
  var cappedIncoming = recentList(incoming, perFeedCap)
  if (targetUrl) {
    for (var k = 0; k < cappedIncoming.length; k++) {
      if (!cappedIncoming[k].feedUrl) cappedIncoming[k].feedUrl = targetUrl
      if (!cappedIncoming[k].subscriptionUrl) cappedIncoming[k].subscriptionUrl = targetUrl
    }
  }

  // Keep articles from other feeds intact
  var others = []
  if (targetUrl) {
    for (var i = 0; i < existing.length; i++) {
      var it = existing[i]
      var itemFeed = String((it && (it.feedUrl || it.subscriptionUrl)) || "").trim()
      if (itemFeed !== targetUrl) {
        others.push(it)
      }
    }
  } else {
    others = existing.slice()
  }

  // Combine new incoming articles with existing others (incoming first so newest data takes precedence)
  var combined = cappedIncoming.concat(others)

  // Deduplicate by itemIdentity
  var seen = {}
  var deduped = []
  for (var j = 0; j < combined.length; j++) {
    var item = combined[j]
    var id = itemIdentity(item)
    if (!id || seen[id]) continue
    seen[id] = true
    deduped.push(item)
  }

  // Sort newest first and cap total stored articles
  deduped = recentList(deduped, Math.min(deduped.length || 1, MAX_TOTAL_ARTICLES))

  // Prune by retention days
  var pruned = pruneArticlesByRetention(deduped, retentionDays)

  // Enrich with subscription metadata
  return enrichArticles(pruned, subscriptions)
}

export function extractCategories(subscriptions, articles, readSet) {
  var subs = normalizeSubscriptions(subscriptions)
  var arts = enrichArticles(articles, subs)
  var reads = readSet || []

  var catNamesMap = {}
  var countsByLower = {}
  for (var i = 0; i < subs.length; i++) {
    var sub = subs[i]
    if (sub.category && !catNamesMap[sub.category]) {
      catNamesMap[sub.category] = true
      countsByLower[sub.category.toLowerCase()] = { count: 0, unreadCount: 0 }
    }
    if (Array.isArray(sub.categoryPath)) {
      for (var p = 0; p < sub.categoryPath.length; p++) {
        var pName = String(sub.categoryPath[p] || "").trim()
        if (pName && !catNamesMap[pName]) {
          catNamesMap[pName] = true
          countsByLower[pName.toLowerCase()] = { count: 0, unreadCount: 0 }
        }
      }
    }
  }

  var totalCount = arts.length
  var totalUnread = 0
  for (var a = 0; a < arts.length; a++) {
    var item = arts[a]
    var itemUnread = !isRead(reads, item)
    if (itemUnread) totalUnread++

    var matched = {}
    var catLower = String(item.category || "").trim().toLowerCase()
    if (catLower && countsByLower[catLower]) {
      matched[catLower] = true
    }
    if (Array.isArray(item.categoryPath)) {
      for (var cp = 0; cp < item.categoryPath.length; cp++) {
        var segLower = String(item.categoryPath[cp] || "").trim().toLowerCase()
        if (segLower && countsByLower[segLower]) {
          matched[segLower] = true
        }
      }
    }
    for (var key in matched) {
      countsByLower[key].count++
      if (itemUnread) countsByLower[key].unreadCount++
    }
  }

  var catNames = Object.keys(catNamesMap).sort()
  var list = [
    { id: "all", name: "All", count: totalCount, unreadCount: totalUnread }
  ]

  for (var k = 0; k < catNames.length; k++) {
    var name = catNames[k]
    var stats = countsByLower[name.toLowerCase()] || { count: 0, unreadCount: 0 }
    list.push({
      id: name,
      name: name,
      count: stats.count,
      unreadCount: stats.unreadCount
    })
  }

  return list
}

export function filterReaderArticles(articles, options) {
  var opts = options || {}
  var category = String(opts.category || "all").trim()
  var unreadOnly = Boolean(opts.unreadOnly)
  var search = String(opts.search || "").trim().toLowerCase()
  var readSet = opts.readSet || []
  var list = opts.alreadyEnriched ? (articles || []) : enrichArticles(articles, opts.subscriptions)

  var out = []
  for (var i = 0; i < list.length; i++) {
    var item = list[i] || {}

    if (!matchCategory(item, category)) continue
    if (unreadOnly && isRead(readSet, item)) continue

    if (search) {
      var catStr = Array.isArray(item.categoryPath) ? item.categoryPath.join(" ") : (item.category || "")
      var hay = [item.title, item.excerpt, item.feedName, item.feedTitle, catStr, item.link, item.feedUrl].join(" ").toLowerCase()
      if (hay.indexOf(search) === -1) continue
    }

    out.push(item)
  }

  return out
}

// Finds the nearest unread article before (direction < 0) or after
// (direction > 0) the current one in list order. The current article is
// usually already read, so the list must still contain it to anchor the
// search; when it is missing, the search starts from the list edge.
export function adjacentUnreadArticle(articles, readSet, current, direction) {
  var list = articles || []
  var step = direction < 0 ? -1 : 1
  var currentId = itemIdentity(current)
  var start = -1
  for (var i = 0; currentId && i < list.length; i++) {
    if (itemIdentity(list[i]) === currentId) {
      start = i
      break
    }
  }
  if (start === -1) start = step > 0 ? -1 : list.length
  for (var j = start + step; j >= 0 && j < list.length; j += step) {
    if (!isRead(readSet, list[j])) return list[j]
  }
  return null
}
