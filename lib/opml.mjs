import { extractDomainTitle, httpsFeedUrls, isHttpsUrl, normalizeFeedInputUrl } from "./url.mjs"
import { clampText, escapeXml, getXmlAttr } from "./scanner.mjs"

// OPML is untrusted input. Bound what one import can create so a crafted file
// cannot turn nesting depth x feed count into unbounded work in the shell.
export var MAX_CATEGORY_DEPTH = 8
export var MAX_CATEGORY_NAME_LENGTH = 200
export var MAX_SUBSCRIPTION_TITLE_LENGTH = 300
export var MAX_OPML_FEEDS = 1000
// Total subscriptions across all imports and manual adds. Each refresh makes at
// most 6 requests per subscription (ADR 0009), so this bounds one refresh.
export var MAX_SUBSCRIPTIONS = 1000

export function normalizeCategoryPath(path) {
  var out = []
  if (!Array.isArray(path)) return out
  for (var i = 0; i < path.length && out.length < MAX_CATEGORY_DEPTH; i++) {
    var name = clampText(path[i], MAX_CATEGORY_NAME_LENGTH)
    if (name) out.push(name)
  }
  return out
}

export function normalizeSubscriptions(rawSubscriptions, rawFeedUrls) {
  var subs = []
  if (typeof rawSubscriptions === "string") {
    var trimmed = rawSubscriptions.trim()
    if (trimmed.indexOf("[") === 0) {
      try {
        var parsed = JSON.parse(trimmed)
        if (Array.isArray(parsed)) subs = parsed
      } catch (e) {}
    }
  } else if (Array.isArray(rawSubscriptions)) {
    subs = rawSubscriptions.slice()
  }

  var existingMap = {}
  var out = []
  for (var i = 0; i < subs.length && out.length < MAX_SUBSCRIPTIONS; i++) {
    var s = subs[i]
    if (s && typeof s === "object" && isHttpsUrl(s.url)) {
      var u = String(s.url || "").trim()
      if (!existingMap[u]) {
        var catPath = normalizeCategoryPath(Array.isArray(s.categoryPath)
          ? s.categoryPath
          : (s.category ? [s.category] : []))
        var normSub = {
          url: u,
          title: clampText(s.title, MAX_SUBSCRIPTION_TITLE_LENGTH) || extractDomainTitle(u),
          categoryPath: catPath,
          category: catPath.length ? catPath[catPath.length - 1] : "",
          enabled: s.enabled !== false
        }
        existingMap[u] = normSub
        out.push(normSub)
      }
    } else if (typeof s === "string" && isHttpsUrl(s)) {
      var uStr = s.trim()
      if (!existingMap[uStr]) {
        var plainSub = {
          url: uStr,
          title: extractDomainTitle(uStr),
          categoryPath: [],
          category: "",
          enabled: true
        }
        existingMap[uStr] = plainSub
        out.push(plainSub)
      }
    }
  }

  // Migration from legacy rawFeedUrls
  var fallbackUrls = httpsFeedUrls(rawFeedUrls)
  for (var j = 0; j < fallbackUrls.length && out.length < MAX_SUBSCRIPTIONS; j++) {
    var url = fallbackUrls[j]
    if (!existingMap[url]) {
      var newSub = {
        url: url,
        title: extractDomainTitle(url),
        categoryPath: [],
        category: "",
        enabled: true
      }
      existingMap[url] = newSub
      out.push(newSub)
    }
  }

  return out
}

export function serializeSubscriptions(subscriptions) {
  return JSON.stringify(normalizeSubscriptions(subscriptions))
}

export function parseOpmlStructured(text) {
  var raw = String(text || "").trim()
  if (!raw) return { subscriptions: [], categories: [], totalFound: 0, invalidCount: 0, duplicateCount: 0, skippedCount: 0 }

  var subscriptions = []
  var seenUrls = {}
  // One entry per open <outline>, so closing tags stay balanced. Only the first
  // MAX_CATEGORY_DEPTH named folders are kept in namedPath; deeper folders still
  // nest but add nothing, so each feed copies at most MAX_CATEGORY_DEPTH names.
  var openNamed = []
  var namedPath = []
  var invalidCount = 0
  var duplicateCount = 0
  var skippedCount = 0
  var totalFound = 0

  // `<outline ...>`, `<outline .../>` and `</outline>`, scanned linearly (see
  // scanElements); an opening with no '>' after it ends the scan.
  var tagRe = /<\/?outline\b/gi
  var match

  while ((match = tagRe.exec(raw))) {
    var gt = raw.indexOf(">", match.index + match[0].length)
    if (gt === -1) break
    tagRe.lastIndex = gt + 1
    var attrs = raw.slice(match.index + match[0].length, gt)
    var isSelfClosing = attrs.charAt(attrs.length - 1) === "/"
    if (isSelfClosing) attrs = attrs.slice(0, -1)
    var isClosingTag = match[0].charAt(1) === "/"

    if (isClosingTag) {
      if (openNamed.length > 0 && openNamed.pop()) namedPath.pop()
      continue
    }

    var xmlUrl = getXmlAttr(attrs, "xmlUrl")
    var title = getXmlAttr(attrs, "title") || getXmlAttr(attrs, "text") || ""
    var textAttr = getXmlAttr(attrs, "text") || getXmlAttr(attrs, "title") || ""

    if (xmlUrl) {
      totalFound++
      if (!isHttpsUrl(xmlUrl)) {
        invalidCount++
      } else if (seenUrls[xmlUrl]) {
        duplicateCount++
      } else if (subscriptions.length >= MAX_OPML_FEEDS) {
        skippedCount++
      } else {
        seenUrls[xmlUrl] = true
        var catPath = namedPath.slice()
        subscriptions.push({
          url: xmlUrl,
          title: clampText(title, MAX_SUBSCRIPTION_TITLE_LENGTH) || extractDomainTitle(xmlUrl),
          categoryPath: catPath,
          category: catPath.length ? catPath[catPath.length - 1] : "",
          enabled: true
        })
      }
    }

    if (!isSelfClosing) {
      var named = false
      if (!xmlUrl && namedPath.length < MAX_CATEGORY_DEPTH) {
        var catName = clampText(textAttr || title, MAX_CATEGORY_NAME_LENGTH) || "Uncategorized"
        namedPath.push(catName)
        named = true
      }
      openNamed.push(named)
    }
  }

  var catMap = {}
  for (var i = 0; i < subscriptions.length; i++) {
    var sub = subscriptions[i]
    if (sub.categoryPath && sub.categoryPath.length) {
      for (var c = 0; c < sub.categoryPath.length; c++) {
        var cName = sub.categoryPath[c]
        catMap[cName] = (catMap[cName] || 0) + 1
      }
    }
  }

  return {
    subscriptions: subscriptions,
    categories: Object.keys(catMap),
    totalFound: totalFound,
    invalidCount: invalidCount,
    duplicateCount: duplicateCount,
    skippedCount: skippedCount
  }
}

export function parseOpmlDetails(text) {
  var structured = parseOpmlStructured(text)
  var validUrls = []
  for (var i = 0; i < structured.subscriptions.length; i++) {
    validUrls.push(structured.subscriptions[i].url)
  }
  return {
    feeds: validUrls,
    subscriptions: structured.subscriptions,
    categories: structured.categories,
    invalidCount: structured.invalidCount,
    duplicateCount: structured.duplicateCount,
    skippedCount: structured.skippedCount,
    totalFound: structured.totalFound
  }
}

export function parseOpml(text) {
  return parseOpmlDetails(text).feeds
}

export function parseSharePayload(text) {
  var raw = String(text || "").trim()
  if (!raw) return []
  try {
    var data = JSON.parse(raw)
    if (data && typeof data === "object") {
      if (data.feeds) return httpsFeedUrls(data.feeds)
      if (data.omarchyRss && data.urls) return httpsFeedUrls(data.urls)
    }
  } catch (e) {}
  var fromOpml = parseOpml(raw)
  if (fromOpml.length) return fromOpml
  return httpsFeedUrls(raw)
}

// Import details for OPML, falling back to JSON share payloads or plain URL
// lists, with the same per-import feed limit as OPML.
export function parseImportDetails(text) {
  var details = parseOpmlDetails(text)
  if (details.feeds.length) return details
  var parsed = parseSharePayload(text)
  var kept = parsed.slice(0, MAX_OPML_FEEDS)
  return {
    feeds: kept,
    subscriptions: normalizeSubscriptions([], kept),
    categories: [],
    invalidCount: 0,
    duplicateCount: 0,
    skippedCount: parsed.length - kept.length,
    totalFound: parsed.length
  }
}

export function mergeSubscriptions(current, incoming) {
  var existing = normalizeSubscriptions(current)
  var inc = normalizeSubscriptions(incoming)
  var map = {}
  var out = []
  for (var i = 0; i < existing.length; i++) {
    map[existing[i].url] = existing[i]
    out.push(existing[i])
  }
  for (var j = 0; j < inc.length; j++) {
    var s = inc[j]
    if (!map[s.url]) {
      map[s.url] = s
      out.push(s)
    } else {
      if ((!map[s.url].categoryPath || !map[s.url].categoryPath.length) && s.categoryPath && s.categoryPath.length) {
        map[s.url].categoryPath = s.categoryPath
        map[s.url].category = s.category
      }
      if (s.title && s.title !== s.url && (!map[s.url].title || map[s.url].title === map[s.url].url)) {
        map[s.url].title = s.title
      }
    }
  }
  return out
}

export function getAvailableCategories(subscriptions) {
  var subs = normalizeSubscriptions(subscriptions)
  var map = {}
  var out = []

  for (var i = 0; i < subs.length; i++) {
    var sub = subs[i]
    var cat = String(sub.category || "").trim()
    var path = Array.isArray(sub.categoryPath) ? sub.categoryPath : []
    var display = path.length > 1 ? path.join(" / ") : cat

    if (display && !map[display.toLowerCase()]) {
      map[display.toLowerCase()] = true
      out.push({
        id: cat || display,
        name: cat || display,
        display: display,
        category: cat || display,
        categoryPath: path.length ? path : [cat || display]
      })
    }
  }

  out.sort(function(a, b) {
    return a.display.toLowerCase().localeCompare(b.display.toLowerCase())
  })

  return out
}

export function normalizeCategorySelection(inputCategory, subscriptions) {
  var raw = String(inputCategory || "").trim()
  if (!raw || raw.toLowerCase() === "no category" || raw.toLowerCase() === "none") {
    return { category: "", categoryPath: [] }
  }

  var subs = normalizeSubscriptions(subscriptions)
  for (var i = 0; i < subs.length; i++) {
    var s = subs[i]
    var cat = String(s.category || "").trim()
    var path = Array.isArray(s.categoryPath) ? s.categoryPath : []
    var pathStr = path.join(" / ").trim()

    if (pathStr && pathStr.toLowerCase() === raw.toLowerCase()) {
      return { category: cat || path[path.length - 1], categoryPath: path }
    }
    if (cat && cat.toLowerCase() === raw.toLowerCase()) {
      return { category: cat, categoryPath: path.length ? path : [cat] }
    }
  }

  if (raw.indexOf("/") !== -1) {
    var parts = raw.split(/\s*\/\s*/).map(function(p) { return p.trim() }).filter(Boolean)
    if (parts.length > 0) {
      return { category: parts[parts.length - 1], categoryPath: parts }
    }
  }

  return { category: raw, categoryPath: [raw] }
}

export function addSubscription(subscriptions, inputUrl, inputTitle, inputCategory) {
  var url = normalizeFeedInputUrl(inputUrl)
  if (!isHttpsUrl(url)) {
    return { ok: false, error: "Please enter a valid HTTPS feed URL", subscriptions: normalizeSubscriptions(subscriptions) }
  }

  var list = normalizeSubscriptions(subscriptions)
  for (var i = 0; i < list.length; i++) {
    if (String(list[i].url || "").trim().toLowerCase() === url.toLowerCase()) {
      return { ok: false, error: "Already subscribed", subscriptions: list }
    }
  }
  if (list.length >= MAX_SUBSCRIPTIONS) {
    return { ok: false, error: "Subscription limit reached (" + MAX_SUBSCRIPTIONS + ")", subscriptions: list }
  }

  var title = String(inputTitle || "").trim() || extractDomainTitle(url)
  var catInfo = normalizeCategorySelection(inputCategory, list)

  var newSub = {
    url: url,
    title: title,
    categoryPath: catInfo.categoryPath,
    category: catInfo.category,
    enabled: true
  }

  var next = [newSub].concat(list)
  return { ok: true, newSub: newSub, subscriptions: next }
}

export function updateSubscription(subscriptions, originalUrl, inputUrl, inputTitle, inputCategory) {
  var original = String(originalUrl || "").trim().toLowerCase()
  var url = normalizeFeedInputUrl(inputUrl)
  var list = normalizeSubscriptions(subscriptions)

  if (!original) {
    return { ok: false, error: "Missing subscription to update", subscriptions: list }
  }
  if (!isHttpsUrl(url)) {
    return { ok: false, error: "Please enter a valid HTTPS feed URL", subscriptions: list }
  }

  var target = null
  for (var i = 0; i < list.length; i++) {
    var existingUrl = String(list[i].url || "").trim().toLowerCase()
    if (existingUrl === original) target = list[i]
    else if (existingUrl === url.toLowerCase()) {
      return { ok: false, error: "Already subscribed", subscriptions: list }
    }
  }

  if (!target) {
    return { ok: false, error: "Subscription not found", subscriptions: list }
  }

  var title = String(inputTitle || "").trim() || extractDomainTitle(url)
  var catInfo = normalizeCategorySelection(inputCategory, list)
  var updated = {
    url: url,
    title: title,
    categoryPath: catInfo.categoryPath,
    category: catInfo.category,
    enabled: target.enabled !== false
  }

  var next = []
  for (var n = 0; n < list.length; n++) {
    if (String(list[n].url || "").trim().toLowerCase() === original) next.push(updated)
    else next.push(list[n])
  }
  return { ok: true, updatedSub: updated, subscriptions: next }
}

export function removeSubscription(subscriptions, targetUrl) {
  var url = String(targetUrl || "").trim().toLowerCase()
  var list = normalizeSubscriptions(subscriptions)
  var next = []
  var removed = null
  for (var i = 0; i < list.length; i++) {
    if (String(list[i].url || "").trim().toLowerCase() === url) {
      removed = list[i]
    } else {
      next.push(list[i])
    }
  }
  return { ok: removed !== null, removed: removed, subscriptions: next }
}

export function calculateImportResult(currentSubs, parsedResult, filename) {
  var current = normalizeSubscriptions(currentSubs)
  var incoming = []
  var invalidCount = 0
  var parsedCategories = []
  var skippedCount = 0

  if (parsedResult && typeof parsedResult === "object") {
    if (parsedResult.subscriptions && Array.isArray(parsedResult.subscriptions)) {
      incoming = normalizeSubscriptions(parsedResult.subscriptions)
    } else if (parsedResult.feeds && Array.isArray(parsedResult.feeds)) {
      incoming = normalizeSubscriptions(parsedResult.feeds)
    } else {
      incoming = normalizeSubscriptions(parsedResult)
    }
    invalidCount = typeof parsedResult.invalidCount === "number" ? parsedResult.invalidCount : 0
    if (Array.isArray(parsedResult.categories)) parsedCategories = parsedResult.categories
    skippedCount = typeof parsedResult.skippedCount === "number" ? parsedResult.skippedCount : 0
  } else {
    incoming = normalizeSubscriptions(parsedResult)
  }

  var currentUrls = {}
  for (var i = 0; i < current.length; i++) currentUrls[current[i].url] = true

  var added = []
  var duplicates = 0
  var overLimit = 0
  for (var j = 0; j < incoming.length; j++) {
    if (!currentUrls[incoming[j].url]) {
      if (current.length + added.length >= MAX_SUBSCRIPTIONS) {
        overLimit++
        continue
      }
      added.push(incoming[j])
      currentUrls[incoming[j].url] = true
    } else {
      duplicates++
    }
  }

  var nameLabel = filename ? (" from " + filename) : ""
  var parts = []
  if (added.length > 0) {
    parts.push("Imported " + added.length + " feed" + (added.length === 1 ? "" : "s") + nameLabel)
  } else if (duplicates > 0 && overLimit === 0) {
    parts.push("All " + duplicates + " feed" + (duplicates === 1 ? "" : "s") + nameLabel + " already added")
  } else if (overLimit > 0) {
    parts.push("No feeds imported" + nameLabel)
  } else {
    parts.push("No valid feeds found" + nameLabel)
  }
  if (duplicates > 0 && (added.length > 0 || overLimit > 0)) {
    parts.push(duplicates + " duplicate" + (duplicates === 1 ? "" : "s"))
  }
  if (invalidCount > 0) {
    parts.push(invalidCount + " need attention")
  }
  if (skippedCount > 0) {
    parts.push(skippedCount + " skipped (limit " + MAX_OPML_FEEDS + " per import)")
  }
  if (overLimit > 0) {
    parts.push(overLimit + " not added (limit " + MAX_SUBSCRIPTIONS + " subscriptions)")
  }
  var message = parts.join(" · ")
  var nextSubs = mergeSubscriptions(current, added)
  var nextFeeds = []
  for (var k = 0; k < nextSubs.length; k++) nextFeeds.push(nextSubs[k].url)

  return {
    status: (added.length > 0 || duplicates > 0) ? "success" : "error",
    imported: added.length,
    duplicates: duplicates,
    invalid: invalidCount,
    skipped: skippedCount,
    overLimit: overLimit,
    message: message,
    newSubscriptions: nextSubs,
    newFeeds: nextFeeds,
    categories: parsedCategories
  }
}

export function generateOpml(subscriptions) {
  var subs = normalizeSubscriptions(subscriptions)
  var xml = ['<?xml version="1.0" encoding="UTF-8"?>', '<opml version="2.0">', '  <head>', '    <title>Omarchy RSS Subscriptions</title>', '  </head>', '  <body>']

  var byCategory = {}
  var flat = []
  for (var i = 0; i < subs.length; i++) {
    var s = subs[i]
    var cat = s.category || (s.categoryPath && s.categoryPath.length ? s.categoryPath[0] : "")
    if (cat) {
      if (!byCategory[cat]) byCategory[cat] = []
      byCategory[cat].push(s)
    } else {
      flat.push(s)
    }
  }

  var catNames = Object.keys(byCategory).sort()
  for (var c = 0; c < catNames.length; c++) {
    var catName = catNames[c]
    xml.push('    <outline text="' + escapeXml(catName) + '" title="' + escapeXml(catName) + '">')
    var items = byCategory[catName]
    for (var j = 0; j < items.length; j++) {
      var item = items[j]
      xml.push('      <outline type="rss" text="' + escapeXml(item.title) + '" title="' + escapeXml(item.title) + '" xmlUrl="' + escapeXml(item.url) + '"/>')
    }
    xml.push('    </outline>')
  }

  for (var k = 0; k < flat.length; k++) {
    var f = flat[k]
    xml.push('    <outline type="rss" text="' + escapeXml(f.title) + '" title="' + escapeXml(f.title) + '" xmlUrl="' + escapeXml(f.url) + '"/>')
  }

  xml.push('  </body>', '</opml>')
  return xml.join('\n')
}
