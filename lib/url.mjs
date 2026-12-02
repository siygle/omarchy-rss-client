// Every network fetch goes through this argv so curl sees exactly one URL.
// Feed and article URLs come from remote documents (autodiscovered <link>
// hrefs), and curl's URL globbing would expand "[1-9999]" or "{a,b,...}" into
// thousands of transfers. --max-filesize bounds each transfer, not their sum,
// so the shell's stdout collector could grow without limit. -q must be first:
// it stops ~/.curlrc from re-enabling globbing or adding URLs.
export var CURL_USER_AGENT = "omarchy-rss-client/1.0.3"
export var MAX_ARTICLE_BYTES = 1048576
var FEED_ACCEPT = "Accept: application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.9, text/html;q=0.8"
var ARTICLE_ACCEPT = "Accept: text/html, application/xhtml+xml, application/xml;q=0.9, text/plain;q=0.8"

export function maxFeedBytes() {
  return 2097152
}

function secretQueryParamNames() {
  return {
    access_token: true,
    auth: true,
    auth_token: true,
    apikey: true,
    api_key: true,
    key: true,
    password: true,
    passwd: true,
    pwd: true,
    secret: true,
    sig: true,
    signature: true,
    token: true
  }
}

export function isSecretQueryParamName(name) {
  var raw = String(name || "").trim().toLowerCase()
  if (!raw) return false
  raw = raw.replace(/[\[\]\-\.]/g, "_")
  var names = secretQueryParamNames()
  if (names[raw]) return true
  if (/^x_amz_/.test(raw) || /^x_goog_/.test(raw)) return true
  return /(^|_)token($|_)/.test(raw)
    || /(^|_)secret($|_)/.test(raw)
    || /(^|_)password($|_)/.test(raw)
    || /(^|_)(sig|signature)($|_)/.test(raw)
}

export function hasSecretQueryParams(query) {
  var q = String(query || "")
  if (!q) return false
  var parts = q.split(/[&;]/)
  for (var i = 0; i < parts.length; i++) {
    var key = parts[i].split("=")[0]
    try { key = decodeURIComponent(key.replace(/\+/g, " ")) } catch (e) {}
    if (isSecretQueryParamName(key)) return true
  }
  return false
}

export function isHttpsUrl(url) {
  var value = String(url || "").trim()
  if (!value) return false
  if (/\s/.test(value)) return false
  var m = /^https:\/\/([^\/?#]+)([^#]*)?(#.*)?$/i.exec(value)
  if (!m || !m[1]) return false
  var authority = m[1]
  if (authority.indexOf("@") !== -1) return false
  if (!/[A-Za-z0-9]/.test(authority)) return false
  var rest = m[2] || ""
  var qIndex = rest.indexOf("?")
  if (qIndex !== -1 && hasSecretQueryParams(rest.slice(qIndex + 1))) return false
  var fragment = m[3] ? String(m[3]).slice(1) : ""
  if (fragment && hasSecretQueryParams(fragment)) return false
  return true
}

export function curlFetchCommand(url, options) {
  var value = String(url || "").trim()
  if (!isHttpsUrl(value)) return []
  var opts = options || {}
  var command = [
    "curl", "-q", "--globoff", "-fsSL",
    "--proto", "=https",
    "--proto-redir", "=https",
    "--max-redirs", "5",
    "--max-filesize", String(opts.maxBytes || maxFeedBytes()),
    "--max-time", "20",
    "-A", CURL_USER_AGENT,
    "-H", opts.accept || FEED_ACCEPT
  ]
  if (opts.writeOut) command.push("-w", String(opts.writeOut))
  command.push("--url", value)
  return command
}

export function feedFetchCommand(url) {
  return curlFetchCommand(url, { accept: FEED_ACCEPT, writeOut: "\n__OMARCHY_CT__:%{content_type}" })
}

export function articleFetchCommand(url) {
  return curlFetchCommand(url, { accept: ARTICLE_ACCEPT, maxBytes: MAX_ARTICLE_BYTES })
}

export function feedUrls(value) {
  if (value === undefined || value === null) return []
  if (typeof value !== "string" && value.length !== undefined && typeof value !== "function") {
    var fromList = []
    for (var i = 0; i < value.length; i++) {
      var item = String(value[i] || "").trim()
      if (item) fromList.push(item)
    }
    if (fromList.length) return fromList
  }
  var text = String(value)
  var lines = text.split(/\r?\n/)
  var urls = []
  for (var j = 0; j < lines.length; j++) {
    var line = lines[j].trim()
    if (line.length > 0) urls.push(line)
  }
  return urls
}

export function httpsFeedUrls(value) {
  var list = feedUrls(value)
  var out = []
  for (var i = 0; i < list.length; i++) {
    if (isHttpsUrl(list[i])) out.push(list[i])
  }
  return out
}

export function serializeFeedUrls(urls) {
  var list = urls || []
  var lines = []
  for (var i = 0; i < list.length; i++) {
    var line = String(list[i] || "").trim()
    if (line) lines.push(line)
  }
  return lines.join("\n")
}

export function addFeedUrl(urls, url) {
  var next = httpsFeedUrls(serializeFeedUrls(urls))
  var value = String(url || "").trim()
  if (!isHttpsUrl(value)) return next
  for (var i = 0; i < next.length; i++) {
    if (next[i] === value) return next
  }
  next.push(value)
  return next
}

export function removeFeedUrl(urls, url) {
  var next = []
  var value = String(url || "").trim()
  var list = urls || []
  for (var i = 0; i < list.length; i++) {
    if (String(list[i] || "").trim() !== value) next.push(list[i])
  }
  return next
}

export function mergeFeedLists(current, incoming) {
  var next = httpsFeedUrls(serializeFeedUrls(current))
  var add = httpsFeedUrls(serializeFeedUrls(incoming))
  for (var i = 0; i < add.length; i++) next = addFeedUrl(next, add[i])
  return next
}

export function sharePayload(urls) {
  return JSON.stringify({
    omarchyRss: 1,
    feeds: httpsFeedUrls(serializeFeedUrls(urls))
  })
}

export function normalizeFeedInputUrl(input) {
  var s = String(input || "").trim()
  if (!s) return ""
  if (s.indexOf("://") === -1) {
    s = "https://" + s
  }
  return s
}

export function activateUrl(item) {
  if (!item) return ""
  var link = String(item.link || "").trim()
  return isHttpsUrl(link) ? link : ""
}

export function filePathFromUrl(urlOrPath) {
  var raw = String(urlOrPath || "").trim()
  if (!raw) return ""
  if (/^file:\/\//i.test(raw)) {
    var pathOnly = raw.replace(/^file:\/\/(localhost)?/i, "")
    try {
      return decodeURIComponent(pathOnly)
    } catch (e) {
      return pathOnly
    }
  }
  return raw
}

export function filenameFromPath(filePath) {
  var raw = String(filePath || "").trim()
  if (!raw) return ""
  return raw.replace(/^.*[\\\/]/, "")
}

export function redactForLog(value) {
  var s = String(value == null ? "" : value)
  if (!s) return ""
  // Strip URI userinfo and query/fragment that may carry secrets.
  s = s.replace(/([a-z][a-z0-9+.-]*:\/\/)([^\/?#\s]+)@/gi, "$1[REDACTED]@")
  s = s.replace(/([?&#][^=&#\s]*)=([^&#\s]*)/g, function(match, key, _val) {
    var name = String(key || "").replace(/^[?&#]/, "")
    try { name = decodeURIComponent(name.replace(/\+/g, " ")) } catch (e) {}
    if (isSecretQueryParamName(name)) return key + "=[REDACTED]"
    return match
  })
  return s
}

export function extractDomainTitle(url) {
  var str = String(url || "").trim()
  if (!str) return ""
  try {
    var match = /^https?:\/\/([^\/?#@]+@)?([^\/?#]+)/i.exec(str)
    if (match && match[2]) {
      return match[2].replace(/^www\./i, "")
    }
  } catch (e) {}
  return str
}

export function originOf(url) {
  if (!isHttpsUrl(url)) return ""
  var match = String(url || "").match(/^(https:\/\/[^\/]+)/i)
  return match ? match[1] : ""
}

export function resolveUrl(base, href) {
  var ref = String(href || "").trim()
  if (!ref) return ""
  if (/^[a-z][a-z0-9+.-]*:/i.test(ref)) return isHttpsUrl(ref) ? ref : ""
  if (ref.indexOf("//") === 0) {
    if (!isHttpsUrl(base)) return ""
    var joined = "https:" + ref
    return isHttpsUrl(joined) ? joined : ""
  }
  var origin = originOf(base)
  if (!origin) return ""
  var resolved = ""
  if (ref.charAt(0) === "/") resolved = origin + ref
  else {
    var dir = String(base || "").replace(/[?#].*$/, "")
    dir = dir.replace(/\/[^\/]*$/, "/")
    if (dir.indexOf(origin) !== 0) dir = origin + "/"
    resolved = dir + ref
  }
  return isHttpsUrl(resolved) ? resolved : ""
}

export function looksLikeHtml(body) {
  var source = String(body || "")
  if (!source) return false
  if (/<rss\b/i.test(source) || /<feed\b/i.test(source)) return false
  return /<!doctype html/i.test(source) || /<html\b/i.test(source)
}

export function looksLikeFeedText(body) {
  var source = String(body || "")
  if (!source || source.indexOf("\0") !== -1) return false
  if (looksLikeHtml(source)) return true
  return /<\?xml\b/i.test(source) || /<rss\b/i.test(source) || /<feed\b/i.test(source)
}

export function splitFetchedBody(text) {
  var raw = String(text == null ? "" : text)
  var marker = "\n__OMARCHY_CT__:"
  var at = raw.lastIndexOf(marker)
  if (at === -1) {
    if (raw.indexOf("__OMARCHY_CT__:") === 0)
      return { body: "", contentType: raw.slice("__OMARCHY_CT__:".length) }
    return { body: raw, contentType: "" }
  }
  return {
    body: raw.slice(0, at),
    contentType: raw.slice(at + marker.length)
  }
}

export function isFeedTextResponse(contentType, body) {
  var source = String(body || "")
  if (!source || source.length > maxFeedBytes() || source.indexOf("\0") !== -1) return false
  var type = String(contentType || "").split(";")[0].trim().toLowerCase()
  if (!type) return looksLikeFeedText(source)
  if (type.indexOf("image/") === 0 || type.indexOf("audio/") === 0 || type.indexOf("video/") === 0)
    return false
  if (type === "application/octet-stream" || type === "application/pdf" || type === "application/zip")
    return false
  if (
    type === "application/rss+xml" ||
    type === "application/atom+xml" ||
    type === "application/xml" ||
    type === "text/xml" ||
    type === "text/html" ||
    type === "application/xhtml+xml"
  )
    return true
  return looksLikeFeedText(source)
}
