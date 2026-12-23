import { recentListSize } from "./settings.mjs"
import { isHttpsUrl, originOf, resolveUrl } from "./url.mjs"
import {
  attributeValue,
  clampText,
  closingPattern,
  elementBlocks,
  feedContentBlocks,
  findFrom,
  hasOpeningTagMatching,
  htmlToReadableBlocks,
  openingPattern,
  openingTags,
  removeElements,
  scanElements,
  scanOpeningTags,
  stripHtml,
  tagInner
} from "./scanner.mjs"

var RFC822_MONTHS = { jan: 0, feb: 1, mar: 2, apr: 3, may: 4, jun: 5, jul: 6, aug: 7, sep: 8, oct: 9, nov: 10, dec: 11 }
var RFC822_ZONES = { gmt: 0, ut: 0, utc: 0, z: 0, est: -300, edt: -240, cst: -360, cdt: -300, mst: -420, mdt: -360, pst: -480, pdt: -420 }

// Longest date text worth parsing; real RSS and Atom dates are under 40.
var MAX_DATE_TEXT_LENGTH = 128

// Discovery is bounded so a hostile or catch-all HTML endpoint cannot grow the
// fetch queue: each page yields at most this many candidates, and only a
// configured subscription URL may run discovery (one hop, see ADR 0009).
export var MAX_DISCOVERED_FEEDS_PER_PAGE = 5

// A feed is untrusted and its items are kept in state.json, searched, and
// drawn by every list. Bound each text field of an article: a 2 MiB guid,
// title, or description would otherwise be copied into every view and save.
// An identity longer than this is not a real one: the item is omitted, as one
// with no identity is (ADR 0002). An overlong link is dropped rather than
// shortened into a different URL.
export var MAX_ARTICLE_IDENTITY_LENGTH = 2048
export var MAX_ARTICLE_TITLE_LENGTH = 500
export var MAX_ARTICLE_EXCERPT_LENGTH = 20000
export var MAX_FEED_NAME_LENGTH = 300
export var MAX_AUTHOR_LENGTH = 200

// Full article text is laid out as one plain-text block in the reader; a
// page of a megabyte of text would stall the shell while it is shaped. This
// is far beyond any real article (about 30,000 words).
export var MAX_READABLE_TEXT_LENGTH = 200000

// RSS dates ("Tue, 06 Oct 2026 00:00:00 GMT") parsed by hand. QML's
// Date.parse spends ~5ms on each named-zone date, which adds up to seconds of
// blocked UI for feeds with hundreds of items. Returns null when the text is
// not RFC 822 with an explicit zone so the caller can fall back to
// Date.parse, which reads zoneless dates as local time.
export function parseRfc822Date(text) {
  var m = /^(?:[A-Za-z]{3},?\s+)?(\d{1,2})\s+([A-Za-z]{3})[A-Za-z]*\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s+([A-Za-z]{1,3}|[+-]\d{4})$/.exec(text)
  if (!m) return null
  var month = RFC822_MONTHS[m[2].toLowerCase()]
  if (month === undefined) return null
  var year = Number(m[3])
  if (m[3].length === 2) year += year < 50 ? 2000 : 1900
  var offset = 0
  var zone = m[7]
  if (zone[0] === "+" || zone[0] === "-") {
    var mins = Number(zone.substr(1, 2)) * 60 + Number(zone.substr(3, 2))
    offset = zone[0] === "-" ? -mins : mins
  } else {
    offset = RFC822_ZONES[zone.toLowerCase()]
    if (offset === undefined) return null
  }
  // setUTCFullYear keeps years below 100 literal, unlike Date.UTC.
  var date = new Date(0)
  date.setUTCFullYear(year, month, Number(m[1]))
  date.setUTCHours(Number(m[4]), Number(m[5]), Number(m[6] || 0), 0)
  return date.getTime() - offset * 60000
}

export function parsePubDate(text) {
  var raw = stripHtml(text)
  if (!raw || raw.length > MAX_DATE_TEXT_LENGTH) return null
  var ms = parseRfc822Date(raw)
  if (ms === null) ms = Date.parse(raw)
  if (!isFinite(ms)) return null
  return ms
}

export function recentList(items, n) {
  var size = recentListSize(n)
  var copy = (items || []).slice()
  // Ties (feeds that publish only a date share midnight) break on identity,
  // so the order does not depend on which feed finished fetching last.
  copy.sort(function (a, b) {
    var aDate = a && a.pubDateMs != null && isFinite(a.pubDateMs) ? a.pubDateMs : null
    var bDate = b && b.pubDateMs != null && isFinite(b.pubDateMs) ? b.pubDateMs : null
    if (aDate !== bDate) {
      if (aDate === null) return 1
      if (bDate === null) return -1
      return bDate - aDate
    }
    var aId = a && a.identity ? String(a.identity) : ""
    var bId = b && b.identity ? String(b.identity) : ""
    if (aId < bId) return -1
    if (aId > bId) return 1
    return 0
  })
  return copy.slice(0, size)
}

export function boundedArticle(article) {
  var link = String(article.link || "")
  article.link = link.length > MAX_ARTICLE_IDENTITY_LENGTH ? "" : link
  article.title = clampText(article.title, MAX_ARTICLE_TITLE_LENGTH)
  article.excerpt = clampText(article.excerpt, MAX_ARTICLE_EXCERPT_LENGTH)
  article.feedName = clampText(article.feedName, MAX_FEED_NAME_LENGTH)
  if (article.author !== undefined && article.author !== null) {
    article.author = clampText(article.author, MAX_AUTHOR_LENGTH)
  }
  return article
}

function alternateLink(block) {
  var tags = openingTags(String(block || ""), "link")
  var fallback = ""
  for (var i = 0; i < tags.length; i++) {
    var href = attributeValue(tags[i], "href")
    if (!href) continue
    var rel = attributeValue(tags[i], "rel")
    if (!rel || rel === "alternate") return href
    if (!fallback) fallback = href
  }
  return fallback
}

// Stripping item bodies dominates parse time and only the newest
// `maxItems` survive mergeFeedArticles, so callers that know the cap pass it
// to skip that work for everything else. Order matches recentList so the
// kept set is the same one the merge would keep.
function keepRecentCandidates(candidates, maxItems) {
  if (maxItems === undefined || maxItems === null) return candidates
  return recentList(candidates, maxItems)
}

// From the first <channel> opening to the last </channel>, like the greedy
// `<channel\b[\s\S]*<\/channel>`; the whole source when there is none.
function channelText(source) {
  var open = findFrom(openingPattern("channel"), source, 0)
  if (!open) return source
  var close = closingPattern("channel", false)
  var end = -1
  var from = open.index + open[0].length
  var c
  while ((c = findFrom(close, source, from))) {
    end = c.index + c[0].length
    from = end
  }
  return end === -1 ? source : source.slice(open.index, end)
}

export function parseAtom(xml, maxItems) {
  var source = String(xml || "")
  if (!/<feed\b/i.test(source)) return { ok: false, feedName: "", items: [] }

  var entries = []
  var outside = []
  var outsideFrom = 0
  scanElements(source, "entry", null, function(start, contentStart, contentEnd, end) {
    entries.push(source.slice(start, end))
    outside.push(source.slice(outsideFrom, start))
    outsideFrom = end
  })
  outside.push(source.slice(outsideFrom))
  var withoutEntries = outside.join("")
  var feedName = stripHtml(tagInner(withoutEntries, "title"))
  var feedAuthorBlock = tagInner(withoutEntries, "author")
  var feedAuthor = stripHtml(tagInner(feedAuthorBlock, "name")) || stripHtml(feedAuthorBlock)
  var candidates = []
  for (var i = 0; i < entries.length; i++) {
    var block = entries[i]
    var identity = stripHtml(tagInner(block, "id")) || alternateLink(block)
    if (!identity || identity.length > MAX_ARTICLE_IDENTITY_LENGTH) continue
    var published = parsePubDate(tagInner(block, "published"))
    if (published == null) published = parsePubDate(tagInner(block, "updated"))
    candidates.push({ block: block, identity: identity, pubDateMs: published })
  }
  var items = []
  var kept = keepRecentCandidates(candidates, maxItems)
  for (var k = 0; k < kept.length; k++) {
    var entry = kept[k].block
    var entryAuthorBlock = tagInner(entry, "author")
    var entryAuthor = stripHtml(tagInner(entryAuthorBlock, "name")) || stripHtml(entryAuthorBlock) || feedAuthor
    var itemObj = {
      identity: kept[k].identity,
      link: alternateLink(entry),
      title: stripHtml(tagInner(entry, "title")),
      excerpt: feedContentBlocks(tagInner(entry, "content"), MAX_ARTICLE_EXCERPT_LENGTH) || feedContentBlocks(tagInner(entry, "summary"), MAX_ARTICLE_EXCERPT_LENGTH),
      feedName: feedName,
      pubDateMs: kept[k].pubDateMs
    }
    if (entryAuthor) itemObj.author = entryAuthor
    items.push(boundedArticle(itemObj))
  }
  return { ok: true, feedName: clampText(feedName, MAX_FEED_NAME_LENGTH), items: items }
}

export function parseRss20(xml, maxItems) {
  var source = String(xml || "")
  var hasRss20 = hasOpeningTagMatching(source, "rss", /version\s*=\s*["']2\.0["']/i)
  var hasAtomFeed = hasOpeningTagMatching(source, "feed", /xmlns\s*=\s*["'][^"']*Atom/i)
  if (!hasRss20 || hasAtomFeed) {
    return { ok: false, feedName: "", items: [] }
  }

  var channel = channelText(source)
  var feedName = stripHtml(tagInner(channel, "title"))
  var itemBlocks = elementBlocks(channel, "item")
  var candidates = []
  for (var i = 0; i < itemBlocks.length; i++) {
    var block = itemBlocks[i]
    var guid = stripHtml(tagInner(block, "guid"))
    var link = stripHtml(tagInner(block, "link"))
    var identity = guid || link
    if (!identity || identity.length > MAX_ARTICLE_IDENTITY_LENGTH) continue
    candidates.push({ block: block, identity: identity, link: link, pubDateMs: parsePubDate(tagInner(block, "pubDate")) })
  }
  var items = []
  var kept = keepRecentCandidates(candidates, maxItems)
  for (var k = 0; k < kept.length; k++) {
    var item = kept[k].block
    var contentEncoded = feedContentBlocks(tagInner(item, "content:encoded"), MAX_ARTICLE_EXCERPT_LENGTH)
    var description = feedContentBlocks(tagInner(item, "description"), MAX_ARTICLE_EXCERPT_LENGTH)
    var author = stripHtml(tagInner(item, "dc:creator")) || stripHtml(tagInner(item, "author"))
    var rssObj = {
      identity: kept[k].identity,
      link: kept[k].link,
      title: stripHtml(tagInner(item, "title")),
      excerpt: contentEncoded || description,
      feedName: feedName,
      pubDateMs: kept[k].pubDateMs
    }
    if (author) rssObj.author = author
    items.push(boundedArticle(rssObj))
  }
  return { ok: true, feedName: clampText(feedName, MAX_FEED_NAME_LENGTH), items: items }
}

// Passing `maxItems` returns only the newest items, in recentList order.
export function parseFeed(xml, maxItems) {
  var rss = parseRss20(xml, maxItems)
  if (rss.ok) return rss
  return parseAtom(xml, maxItems)
}

export function discoverFeedUrls(html, pageUrl) {
  var source = String(html || "")
  var found = []
  scanOpeningTags(source, "link", function(start, nameEnd, end) {
    var tag = source.slice(start, end)
    var rel = attributeValue(tag, "rel").toLowerCase()
    var type = attributeValue(tag, "type").toLowerCase()
    var href = attributeValue(tag, "href")
    var isFeedType = type.indexOf("rss+xml") !== -1 || type.indexOf("atom+xml") !== -1
    var isAlternate = rel.indexOf("alternate") !== -1
    if (!href || !isFeedType || !isAlternate) return true
    var absolute = resolveUrl(pageUrl, href)
    if (!isHttpsUrl(absolute)) return true
    var seen = false
    for (var j = 0; j < found.length; j++) if (found[j] === absolute) seen = true
    if (!seen) found.push(absolute)
    return found.length < MAX_DISCOVERED_FEEDS_PER_PAGE
  })
  return found
}

export function guessFeedUrls(pageUrl) {
  var origin = originOf(pageUrl)
  if (!origin) return []
  var paths = ["/feed.xml", "/atom.xml", "/rss.xml", "/feed", "/index.xml"]
  var out = []
  for (var i = 0; i < paths.length; i++) out.push(origin + paths[i])
  return out
}

// A <div> whose class or id names post, article, content, or entry.
function isContentDivTag(tag) {
  var attr = /(?:class|id)=["']([^"']*)["']/gi
  var m
  while ((m = attr.exec(tag))) {
    if (/post|article|content|entry/i.test(m[1])) return true
    // Retry from just after this match's start, as the regex engine would.
    attr.lastIndex = m.index + 1
  }
  return false
}

export function extractReadableText(html) {
  var source = String(html || "")
  if (!source) return ""
  var removed = ["script", "style", "noscript", "svg", "nav", "footer", "aside"]
  for (var r = 0; r < removed.length; r++) source = removeElements(source, removed[r], true)

  var candidates = []
  function collect(start, contentStart, contentEnd) {
    var text = htmlToReadableBlocks(source.slice(contentStart, contentEnd), MAX_READABLE_TEXT_LENGTH)
    if (text.length > 120) candidates.push(text)
  }
  scanElements(source, "article", { afterOpenTag: true, allowSpace: true }, collect)
  scanElements(source, "main", { afterOpenTag: true, allowSpace: true }, collect)
  scanElements(source, "div", { afterOpenTag: true, allowSpace: true, accept: isContentDivTag }, collect)
  scanElements(source, "body", { afterOpenTag: true, allowSpace: true }, collect)
  if (candidates.length === 0) return clampText(htmlToReadableBlocks(source, MAX_READABLE_TEXT_LENGTH), MAX_READABLE_TEXT_LENGTH)
  candidates.sort(function(a, b) { return b.length - a.length })
  return clampText(candidates[0], MAX_READABLE_TEXT_LENGTH)
}

// The blocks of a readable article text from extractReadableText, for the
// reader to lay out: { type, text } with type heading (plus level), list
// (plus depth and marker; an empty marker continues the item above), quote,
// code, rule, image (text is the alt text), or paragraph. Text that carries
// no layout syntax comes back as paragraphs, one per blank-line-separated
// run. Every text stays plain: the reader renders it with Text.PlainText.
export function articleBlocks(text) {
  var lines = String(text || "").split("\n")
  var blocks = []
  var i = 0
  while (i < lines.length) {
    var line = lines[i]
    var m
    if (line.trim() === "") { i++; continue }
    if (line === "```") {
      var code = []
      for (i++; i < lines.length && lines[i] !== "```"; i++) code.push(lines[i].replace(/^ ```$/, "```"))
      i++
      blocks.push({ type: "code", text: code.join("\n") })
      continue
    }
    if (line.charAt(0) === ">") {
      var quoted = []
      for (; i < lines.length && lines[i].charAt(0) === ">"; i++) quoted.push(lines[i].replace(/^>\s?/, ""))
      blocks.push({ type: "quote", text: quoted.join("\n") })
      continue
    }
    i++
    if ((m = /^(#{1,6}) (.+)$/.exec(line))) {
      blocks.push({ type: "heading", level: m[1].length, text: m[2] })
    } else if (line === "---") {
      blocks.push({ type: "rule", text: "" })
    } else if ((m = /^\[Image: (.*)\]$/.exec(line))) {
      blocks.push({ type: "image", text: m[1] })
    } else if ((m = /^((?:  )*)(-|\d+\.) (.*)$/.exec(line)) || (m = /^((?:  )+)()(\S.*)$/.exec(line))) {
      var depth = m[1].length / 2 + (m[2] ? 1 : 0)
      blocks.push({ type: "list", depth: Math.max(1, depth), marker: m[2] === "-" ? "•" : m[2], text: m[3] })
    } else {
      var para = [line.replace(/^\\/, "")]
      for (; i < lines.length && lines[i].trim() !== ""; i++) para.push(lines[i].replace(/^\\/, ""))
      blocks.push({ type: "paragraph", text: para.join("\n") })
    }
  }
  return blocks
}
