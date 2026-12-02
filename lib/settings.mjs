export var DEFAULT_RETENTION_DAYS = 30
export var MIN_RETENTION_DAYS = 1
export var MAX_RETENTION_DAYS = 3650

// Settings JSON can be edited by hand, so the per-feed cap has a ceiling well
// above the largest UI choice (50).
export var MAX_ITEMS_PER_FEED = 200

export function barSection(value) {
  var name = String(value || "").trim().toLowerCase()
  if (name === "left" || name === "center" || name === "right") return name
  return "right"
}

export function sectionFromLayout(layout, id) {
  var key = String(id || "")
  var sections = ["left", "center", "right"]
  if (!layout) return ""
  for (var s = 0; s < sections.length; s++) {
    var entries = layout[sections[s]] || []
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      var entryId = entry && typeof entry === "object" ? entry.id : entry
      if (String(entryId || "") === key) return sections[s]
    }
  }
  return ""
}

export function entryFromLayout(layout, ids) {
  var idList = Array.isArray(ids) ? ids : [ids]
  var sections = ["left", "center", "right"]
  if (!layout) return null
  for (var s = 0; s < sections.length; s++) {
    var entries = layout[sections[s]] || []
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      if (entry && typeof entry === "object") {
        for (var k = 0; k < idList.length; k++) {
          if (String(entry.id || "") === String(idList[k] || "")) return entry
        }
      }
    }
  }
  return null
}

export function pollIntervalMinutes(value) {
  var n = Number(value)
  if (value === undefined || value === null || value === "" || !isFinite(n)) return 15
  if (n < 5) return 5
  return n
}

export function recentListSize(value) {
  var n = Number(value)
  if (value === undefined || value === null || value === "" || !isFinite(n)) return 20
  if (n < 1) return 1
  return Math.floor(n)
}

export function maxItemsPerFeed(value) {
  var n = Number(value)
  if (value === undefined || value === null || value === "" || !isFinite(n)) return 10
  if (n < 1) return 1
  if (n > MAX_ITEMS_PER_FEED) return MAX_ITEMS_PER_FEED
  return Math.floor(n)
}

export function normalizeRetentionDays(value, fallback) {
  var fb = DEFAULT_RETENTION_DAYS
  if (fallback !== undefined && fallback !== null && fallback !== "") {
    var fbNum = Number(fallback)
    if (isFinite(fbNum) && fbNum >= MIN_RETENTION_DAYS && fbNum <= MAX_RETENTION_DAYS && Math.floor(fbNum) === fbNum) {
      fb = Math.floor(fbNum)
    }
  }

  if (value === undefined || value === null) return fb
  if (typeof value === "boolean") return fb
  var s = String(value).trim()
  if (!s || !/^[0-9]+$/.test(s)) return fb

  var n = Number(s)
  if (!isFinite(n) || isNaN(n)) return fb
  if (n < MIN_RETENTION_DAYS || n > MAX_RETENTION_DAYS) return fb
  return Math.floor(n)
}

export function pageSize(value) {
  var n = Number(value)
  if (value === undefined || value === null || value === "" || !isFinite(n)) return 10
  if (n < 1) return 1
  if (n > 100) return 100
  return Math.floor(n)
}

export function pageCount(items, perPage) {
  var n = items && items.length ? items.length : 0
  if (n === 0) return 1
  return Math.ceil(n / pageSize(perPage))
}

export function pageIndex(items, page, perPage) {
  var max = pageCount(items, perPage) - 1
  var n = Number(page)
  if (!isFinite(n) || n < 0) return 0
  if (n > max) return max
  return Math.floor(n)
}

export function pageItems(items, page, perPage) {
  var list = items || []
  var size = pageSize(perPage)
  var index = pageIndex(list, page, size)
  var start = index * size
  return list.slice(start, start + size)
}

export function emptyPanelCopy(urls) {
  if (!urls || urls.length === 0) return "Add feed URLs in Settings."
  return "No recent items"
}

export var MIN_UI_FONT_SIZE = 10
export var MAX_UI_FONT_SIZE = 22
export var DEFAULT_UI_FONT_SIZE = 12

export function uiFontSize(value, fallback) {
  var fb = DEFAULT_UI_FONT_SIZE
  if (fallback !== undefined && fallback !== null && fallback !== "") {
    var fbNum = Number(fallback)
    if (isFinite(fbNum)) fb = Math.max(MIN_UI_FONT_SIZE, Math.min(MAX_UI_FONT_SIZE, Math.round(fbNum)))
  }
  if (value === undefined || value === null || value === "") return fb
  var n = Number(value)
  if (!isFinite(n)) return fb
  return Math.max(MIN_UI_FONT_SIZE, Math.min(MAX_UI_FONT_SIZE, Math.round(n)))
}

export function uiFontMetrics(size) {
  var body = uiFontSize(size)
  return {
    caption: Math.max(9, Math.round(body * 0.85)),
    body: body,
    subtitle: Math.round(body * 1.12),
    title: Math.round(body * 1.5),
    icon: Math.round(body * 1.15)
  }
}

export function readerFontSize(value) {
  var n = Number(value)
  if (!isFinite(n)) return 16
  return Math.max(12, Math.min(24, Math.round(n)))
}

export function readerLineHeight(value) {
  var n = Number(value)
  if (!isFinite(n)) return 1.3
  return Math.max(1.0, Math.min(2.0, Math.round(n * 10) / 10))
}

// Rough reading-time estimate: ~230 words/min for space-separated scripts,
// ~500 chars/min for CJK text where words are not space-delimited.
export function readingMinutes(text) {
  var str = String(text || "")
  var cjkPattern = /[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af]/g
  var cjk = (str.match(cjkPattern) || []).length
  var words = (str.replace(cjkPattern, " ").match(/\S+/g) || []).length
  if (cjk === 0 && words === 0) return 0
  return Math.max(1, Math.round(words / 230 + cjk / 500))
}

export function compactCount(value) {
  var n = Number(value)
  if (!isFinite(n) || n <= 0) return "0"
  n = Math.floor(n)
  return n > 99 ? "99+" : String(n)
}

export function rowText(item) {
  if (!item) return ""
  if (item.title) return item.title
  return item.excerpt || ""
}

export function relativeTime(pubDateMs, nowMs) {
  if (pubDateMs == null || !isFinite(pubDateMs)) return ""
  var now = nowMs != null ? nowMs : Date.now()
  var delta = now - pubDateMs
  if (!isFinite(delta) || delta < 0) return ""
  var minutes = Math.floor(delta / 60000)
  if (minutes < 1) return "just now"
  if (minutes < 60) return minutes + "m"
  var hours = Math.floor(minutes / 60)
  if (hours < 24) return hours + "h"
  var days = Math.floor(hours / 24)
  return days + "d"
}
