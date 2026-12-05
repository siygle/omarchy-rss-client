// Every network fetch goes through this argv so curl sees exactly one URL.
// Feed and article URLs come from remote documents (autodiscovered <link>
// hrefs), and curl's URL globbing would expand "[1-9999]" or "{a,b,...}" into
// thousands of transfers. --max-filesize bounds each transfer, not their sum,
// so the shell's stdout collector could grow without limit. -q must be first:
// it stops ~/.curlrc from re-enabling globbing or adding URLs.
export var CURL_USER_AGENT = "omarchy-rss-client/1.1.4"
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

// Strict canonical dotted-decimal IPv4 -> [o0,o1,o2,o3], else null. Exactly
// four parts, each a decimal 0-255 with no leading zero. A leading zero is
// rejected on purpose: curl's inet_aton reads `012` as octal 10, so a naive
// decimal parse and curl would disagree about the address.
function canonicalIpv4(host) {
  var parts = String(host || "").split(".")
  if (parts.length !== 4) return null
  var o = []
  for (var i = 0; i < 4; i++) {
    if (!/^(0|[1-9][0-9]{0,2})$/.test(parts[i])) return null
    var n = Number(parts[i])
    if (n > 255) return null
    o.push(n)
  }
  return o
}

// An IPv4 octet tuple in a range that is not a routable public address: this
// host, private (RFC 1918), loopback, link-local (including cloud metadata
// 169.254.169.254), shared CGNAT, benchmarking, documentation, multicast,
// and reserved space.
function privateIpv4Octets(o) {
  if (o[0] === 0 || o[0] === 10 || o[0] === 127) return true
  if (o[0] === 169 && o[1] === 254) return true                       // link-local + metadata
  if (o[0] === 172 && o[1] >= 16 && o[1] <= 31) return true           // 172.16/12
  if (o[0] === 192 && o[1] === 168) return true                       // 192.168/16
  if (o[0] === 100 && o[1] >= 64 && o[1] <= 127) return true          // 100.64/10 CGNAT
  if (o[0] === 198 && (o[1] === 18 || o[1] === 19)) return true       // 198.18/15 benchmark
  if (o[0] === 192 && o[1] === 0 && o[2] === 0) return true           // 192.0.0/24
  if (o[0] === 192 && o[1] === 0 && o[2] === 2) return true           // TEST-NET-1
  if (o[0] === 198 && o[1] === 51 && o[2] === 100) return true        // TEST-NET-2
  if (o[0] === 203 && o[1] === 0 && o[2] === 113) return true         // TEST-NET-3
  if (o[0] >= 224) return true                                        // multicast + reserved
  return false
}

// A strict-canonical dotted-decimal IPv4 that is not routable-public. A form
// that is not strict-canonical fails closed (treated as non-public) so an
// ambiguous literal is never classed public.
function isPrivateIpv4(host) {
  var o = canonicalIpv4(host)
  return o ? privateIpv4Octets(o) : true
}

// A host shaped like an IPv4 address in any form inet_aton (used by curl and
// getaddrinfo) would accept: dotted or not, decimal, octal (leading zero) or
// hex (0x...). Every such form must be strict-canonical dotted-decimal to be
// allowed; anything else (012.0.0.1, 0x7f.1, 2130706433) is refused before it
// can reach curl or a resolver, since curl would canonicalize it differently
// and possibly into a private address.
function isNumericHost(host) {
  var h = String(host || "").toLowerCase()
  if (!/^[0-9a-f.x]+$/.test(h) || !/[0-9]/.test(h)) return false
  var parts = h.split(".")
  for (var i = 0; i < parts.length; i++) {
    if (!/^(0x[0-9a-f]+|[0-9]+)$/.test(parts[i])) return false
  }
  return true
}

// An IPv6 literal (no brackets) -> its eight 16-bit groups, else null. Accepts
// `::` compression, leading zeros within a group, and a trailing dotted IPv4
// (which must be strict-canonical). Classifying the parsed value, not the
// text, means every spelling of an address (`::1`, `0:0:0:0:0:0:0:1`,
// `::ffff:7f00:1`, `::ffff:127.0.0.1`) gets the same answer.
function parseIpv6(host) {
  var h = String(host || "").toLowerCase()
  if (h.indexOf(":") === -1) return null
  var lastColon = h.lastIndexOf(":")
  if (h.indexOf(".", lastColon) !== -1) {                              // trailing dotted IPv4 -> two groups
    var v4 = canonicalIpv4(h.slice(lastColon + 1))
    if (!v4) return null
    h = h.slice(0, lastColon + 1) + (v4[0] * 256 + v4[1]).toString(16) + ":" + (v4[2] * 256 + v4[3]).toString(16)
  }
  var halves = h.split("::")
  if (halves.length > 2) return null
  var parseGroups = function(s) {
    if (s === "") return []
    var parts = s.split(":")
    var out = []
    for (var i = 0; i < parts.length; i++) {
      if (!/^[0-9a-f]{1,4}$/.test(parts[i])) return null
      out.push(parseInt(parts[i], 16))
    }
    return out
  }
  var head = parseGroups(halves[0])
  if (halves.length === 1) return head && head.length === 8 ? head : null
  var rest = parseGroups(halves[1])
  if (!head || !rest || head.length + rest.length > 7) return null
  var zeros = []
  for (var z = head.length + rest.length; z < 8; z++) zeros.push(0)
  return head.concat(zeros, rest)
}

// An IPv6 literal (no brackets, no zone id) that is not a routable public
// address. Only global unicast (2000::/3) can be public, which already
// excludes unspecified, loopback, IPv4-compatible, discard, unique-local,
// link-local, site-local and multicast space. Within 2000::/3 the IETF
// special-purpose block 2001::/23 (Teredo, benchmarking, ORCHID, ...),
// documentation (2001:db8::/32, 3fff::/20) and 6to4 (2002::/16, which embeds
// an IPv4 address) are refused too. IPv4-mapped (::ffff:0:0/96) and
// well-known NAT64 (64:ff9b::/96) addresses are classified by their IPv4
// part. Anything that does not parse fails closed.
function isPrivateIpv6(host) {
  var g = parseIpv6(host)
  if (!g) return true
  var mapped = g[0] === 0 && g[1] === 0 && g[5] === 0xffff                 // ::ffff:0:0/96
  var nat64 = g[0] === 0x64 && g[1] === 0xff9b && g[5] === 0              // 64:ff9b::/96 (DNS64 answers)
  if ((mapped || nat64) && g[2] === 0 && g[3] === 0 && g[4] === 0) {
    return privateIpv4Octets([g[6] >> 8, g[6] & 255, g[7] >> 8, g[7] & 255])
  }
  if ((g[0] & 0xe000) !== 0x2000) return true                          // not 2000::/3
  if (g[0] === 0x2001 && g[1] < 0x0200) return true                    // 2001::/23
  if (g[0] === 0x2001 && g[1] === 0x0db8) return true                  // 2001:db8::/32
  if (g[0] === 0x2002) return true                                     // 2002::/16 (6to4)
  if (g[0] === 0x3fff && g[1] < 0x1000) return true                    // 3fff::/20
  return false
}

// The authority names a public destination. Rejects private/loopback/
// link-local/reserved IP literals and non-public hostnames (localhost,
// single-label names, and private-use/mDNS suffixes), so an autodiscovered
// or redirected URL cannot steer a fetch at an internal address.
export function isPublicHost(authority) {
  var host = String(authority || "").trim().toLowerCase()
  if (!host) return false
  if (host.charAt(0) === "[") {                                       // bracketed IPv6, optional :port
    var close = host.indexOf("]")
    if (close === -1 || !/^(:\d{1,5})?$/.test(host.slice(close + 1))) return false
    var literal = host.slice(1, close)
    if (literal.indexOf("%") !== -1) return false                     // zone id: link-scoped, never public
    return !isPrivateIpv6(literal)
  }
  if (host.indexOf(":") === host.lastIndexOf(":")) host = host.replace(/:\d+$/, "") // strip :port only for host:port
  if (host.replace(/\.+$/, "") === "") return false
  host = host.replace(/\.+$/, "")                                     // trailing-dot FQDN
  if (host.indexOf(":") !== -1) return !isPrivateIpv6(host)           // bare IPv6
  if (isNumericHost(host)) {                                          // IPv4 in any inet_aton form
    var oc = canonicalIpv4(host)
    return oc ? !privateIpv4Octets(oc) : false                       // non-canonical -> refuse
  }
  if (host === "localhost") return false
  if (/(^|\.)(localhost|local|internal|intranet|lan|corp|home|home\.arpa)$/.test(host)) return false
  if (host.indexOf(".") === -1) return false                          // bare single-label name
  return true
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
  if (!isPublicHost(authority)) return false
  var rest = m[2] || ""
  var qIndex = rest.indexOf("?")
  if (qIndex !== -1 && hasSecretQueryParams(rest.slice(qIndex + 1))) return false
  var fragment = m[3] ? String(m[3]).slice(1) : ""
  if (fragment && hasSecretQueryParams(fragment)) return false
  return true
}

// Host (lowercased, without userinfo or port) and port of a validated HTTPS
// URL. The host keeps its form for a bracketed IPv6 literal (`[::1]`) so it
// can be matched against a URL; `hostForResolve` strips the brackets for DNS
// and address checks. Returns { host, port, literal } or null.
export function urlHostPort(url) {
  var m = /^https:\/\/([^\/?#]+)/i.exec(String(url || "").trim())
  if (!m) return null
  var authority = m[1].toLowerCase()
  var host, port
  if (authority.charAt(0) === "[") {               // [IPv6](:port)
    var close = authority.indexOf("]")
    if (close === -1) return null
    host = authority.slice(0, close + 1)
    var tail = authority.slice(close + 1)
    port = tail.charAt(0) === ":" ? tail.slice(1) : "443"
  } else if (authority.indexOf(":") === authority.lastIndexOf(":") && authority.indexOf(":") !== -1) {
    var at = authority.lastIndexOf(":")           // host:port
    host = authority.slice(0, at)
    port = authority.slice(at + 1)
  } else {
    host = authority                               // bare host or bare IPv6 (no port)
    port = "443"
  }
  if (!/^\d{1,5}$/.test(port) || Number(port) < 1 || Number(port) > 65535) return null
  return { host: host, port: port, literal: isIpLiteralHost(host) }
}

// True when `host` is an IP literal (so curl performs no DNS lookup and the
// address was already validated by isPublicHost). Accepts `[::1]`, a bare
// IPv6 literal, or any inet_aton-shaped IPv4. A non-canonical IPv4 form is
// still a literal here, but isHttpsUrl/isPublicHost reject it first, so a
// host that reaches a fetch as a literal is always a strict-canonical public
// address.
export function isIpLiteralHost(host) {
  var h = String(host || "").trim().toLowerCase()
  if (h.charAt(0) === "[") return true
  if (isNumericHost(h)) return true
  if (h.indexOf(":") !== -1) return true
  return false
}

// DNS name to resolve (brackets stripped from an IPv6 literal, which is not
// resolved anyway).
export function hostForResolve(host) {
  var h = String(host || "").trim().toLowerCase()
  if (h.charAt(0) === "[") return h.slice(1, h.indexOf("]") === -1 ? h.length : h.indexOf("]")).split("%")[0]
  return h
}

// A stalled NSS backend must not pin a fetch slot open, so getent runs under
// an independent `timeout`: it is killed after RESOLVE_TIMEOUT_SECONDS (TERM,
// then KILL two seconds later), which surfaces as a non-zero exit that fails
// the resolve closed and releases the worker.
export var RESOLVE_TIMEOUT_SECONDS = 5

// Resolve a host's addresses through NSS (`getent`), not curl, so the caller
// can check every address before connecting. `getent ahosts` returns both
// address families; its first whitespace-separated token per line is an
// address. Returns the argv.
export function resolveCommand(host) {
  return ["timeout", "-k", "2", String(RESOLVE_TIMEOUT_SECONDS), "getent", "ahosts", hostForResolve(host)]
}

// Distinct addresses in `getent ahosts` output.
export function parseResolvedAddresses(text) {
  var out = []
  var lines = String(text || "").split(/\r?\n/)
  for (var i = 0; i < lines.length; i++) {
    var token = lines[i].trim().split(/\s+/)[0]
    if (token && out.indexOf(token) === -1) out.push(token)
  }
  return out
}

// A curl `--resolve` pin (`host:port:addr1,addr2`) for `url`, or "" when the
// host did not resolve (getent exit != 0 or no addresses) or any resolved
// address is not globally routable. Failing closed here means a name that
// points at a private, loopback, link-local, or metadata address refuses the
// whole fetch instead of letting curl connect to it. Every address is checked
// with the same isPublicHost used for URL hosts, and the pin forces curl to
// connect only to those exact addresses (no second, unchecked DNS lookup).
export function publicResolvePin(url, exitCode, getentOutput) {
  var hp = urlHostPort(url)
  if (!hp || hp.literal) return ""
  if (Number(exitCode) !== 0) return ""
  var addrs = parseResolvedAddresses(getentOutput)
  if (!addrs.length) return ""
  for (var i = 0; i < addrs.length; i++) {
    if (!isPublicHost(addrs[i])) return ""
  }
  return hp.host + ":" + hp.port + ":" + addrs.join(",")
}

export function curlFetchCommand(url, options) {
  var value = String(url || "").trim()
  if (!isHttpsUrl(value)) return []
  var opts = options || {}
  // Redirects are never followed by curl (--max-redirs 0, no -L). curl cannot
  // re-check each hop's host, so a redirect to a private HTTPS address would
  // otherwise be reached. Instead the target is reported as %{redirect_url};
  // the caller validates it with isHttpsUrl (public-only) and re-fetches it as
  // a new, separately bounded hop. -q is first so ~/.curlrc adds nothing.
  // --noproxy "*" keeps every request on the validated route: with an
  // http_proxy/https_proxy/ALL_PROXY in the environment, curl would otherwise
  // hand the hostname to the proxy, which does its own DNS and defeats the
  // --resolve pin. Bypassing the proxy for all hosts forces a direct
  // connection to the pre-validated address. (-q already ignores ~/.curlrc.)
  var command = [
    "curl", "-q", "--globoff", "-fsS",
    "--proto", "=https",
    "--noproxy", "*",
    "--max-redirs", "0",
    "--max-filesize", String(opts.maxBytes || maxFeedBytes()),
    "--max-time", "20",
    "-A", CURL_USER_AGENT,
    "-H", opts.accept || FEED_ACCEPT,
    "-w", "\n__OMARCHY_LOC__:%{redirect_url}" + (opts.writeContentType ? "\n__OMARCHY_CT__:%{content_type}" : "")
  ]
  // A name host is pinned to pre-validated public addresses; curl then does no
  // DNS of its own, closing the gap where a public-looking name resolves to a
  // private address. An IP-literal host needs no pin (already validated, no
  // DNS happens). A caller that needs a name resolved but passes no pin gets
  // no command, so an unresolved or private name cannot fall through to a
  // curl-side lookup.
  if (opts.resolve) {
    command.push("--resolve", String(opts.resolve))
  } else {
    var hp = urlHostPort(value)
    if (hp && !hp.literal) return []
  }
  command.push("--url", value)
  return command
}

// `resolvePin` is a validated `host:port:addr,...` pin from publicResolvePin.
// It is required for a name host (without it the builder returns []); it is
// ignored for an IP-literal host, which needs no DNS.
export function feedFetchCommand(url, resolvePin) {
  return curlFetchCommand(url, { accept: FEED_ACCEPT, writeContentType: true, resolve: resolvePin })
}

export function articleFetchCommand(url, resolvePin) {
  return curlFetchCommand(url, { accept: ARTICLE_ACCEPT, maxBytes: MAX_ARTICLE_BYTES, resolve: resolvePin })
}

// At most this many validated redirect hops per fetched URL.
export var MAX_REDIRECT_HOPS = 5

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
  var contentType = ""
  var ctMarker = "\n__OMARCHY_CT__:"
  var ctAt = raw.lastIndexOf(ctMarker)
  if (ctAt !== -1) {
    contentType = raw.slice(ctAt + ctMarker.length)
    raw = raw.slice(0, ctAt)
  } else if (raw.indexOf("__OMARCHY_CT__:") === 0) {
    return { body: "", contentType: raw.slice("__OMARCHY_CT__:".length), redirectUrl: "" }
  }
  var redirectUrl = ""
  var locMarker = "\n__OMARCHY_LOC__:"
  var locAt = raw.lastIndexOf(locMarker)
  if (locAt !== -1) {
    redirectUrl = raw.slice(locAt + locMarker.length).trim()
    raw = raw.slice(0, locAt)
  } else if (raw.indexOf("__OMARCHY_LOC__:") === 0) {
    redirectUrl = raw.slice("__OMARCHY_LOC__:".length).trim()
    raw = ""
  }
  return { body: raw, contentType: contentType, redirectUrl: redirectUrl }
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
