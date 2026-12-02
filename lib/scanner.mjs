// Linear scanning. Feed bodies, article pages, and OPML files are untrusted.
// A lazy `<tag ...>[\s\S]*?</tag>` or `<[^>]+>` regex rescans the rest of the
// text from every opening that never closes, so a crafted 2 MiB body full of
// unclosed tags is quadratic. These helpers only search forward from where
// the previous search stopped, and stop at the first opening that cannot
// close: a later opening has even less text left in which to find its '>' or
// closing tag. Openings and closings pair the way the replaced regexes did.
var SCAN_PATTERNS = {}

export function clampText(value, maxLength) {
  var s = String(value == null ? "" : value).trim()
  return s.length > maxLength ? s.slice(0, maxLength).trim() : s
}

export function escapeXml(str) {
  return String(str || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;")
}

export function scanPattern(source) {
  if (!SCAN_PATTERNS[source]) SCAN_PATTERNS[source] = new RegExp(source, "gi")
  return SCAN_PATTERNS[source]
}

export function openingPattern(tag) {
  return scanPattern("<" + tag + "\\b")
}

export function closingPattern(tag, allowSpace) {
  return scanPattern("</" + tag + (allowSpace ? "\\s*>" : ">"))
}

export function findFrom(pattern, source, from) {
  pattern.lastIndex = from
  return pattern.exec(source)
}

// Calls visit(start, contentStart, contentEnd, end) for each element in order,
// pairing each opening with the first closing tag after it; the next search
// starts after that closing tag. With `afterOpenTag` the content starts after
// the opening tag's '>' (`<tag\b[^>]*>([\s\S]*?)</tag\s*>`); without it the
// element is `<tag\b[\s\S]*?</tag>`. visit returns false to stop.
// `accept(openingTag)` may skip an opening; the search then resumes after its
// '>', so an accepted element nested inside a skipped one is still found.
export function scanElements(source, tag, options, visit) {
  var afterOpenTag = options && options.afterOpenTag === true
  var accept = options && options.accept
  var close = closingPattern(tag, options && options.allowSpace === true)
  var open = openingPattern(tag)
  var from = 0
  while (from <= source.length) {
    var o = findFrom(open, source, from)
    if (!o) return
    var contentStart = o.index + o[0].length
    if (afterOpenTag) {
      var gt = source.indexOf(">", contentStart)
      if (gt === -1) return
      if (accept && !accept(source.slice(o.index, gt + 1))) {
        from = gt + 1
        continue
      }
      contentStart = gt + 1
    }
    var c = findFrom(close, source, contentStart)
    if (!c) return
    var end = c.index + c[0].length
    if (visit(o.index, contentStart, c.index, end) === false) return
    from = end
  }
}

// Calls visit(start, nameEnd, end) for each opening tag `<tag\b[^>]*>` in
// order; the next search starts after its '>'. visit returns false to stop.
export function scanOpeningTags(source, tag, visit) {
  var open = openingPattern(tag)
  var from = 0
  while (from <= source.length) {
    var o = findFrom(open, source, from)
    if (!o) return
    var gt = source.indexOf(">", o.index + o[0].length)
    if (gt === -1) return
    if (visit(o.index, o.index + o[0].length, gt + 1) === false) return
    from = gt + 1
  }
}

export function elementBlocks(source, tag) {
  var blocks = []
  scanElements(source, tag, null, function(start, contentStart, contentEnd, end) {
    blocks.push(source.slice(start, end))
  })
  return blocks
}

export function removeElements(source, tag, allowSpace) {
  var parts = []
  var from = 0
  scanElements(source, tag, { allowSpace: allowSpace }, function(start, contentStart, contentEnd, end) {
    parts.push(source.slice(from, start), " ")
    from = end
  })
  if (!parts.length) return source
  parts.push(source.slice(from))
  return parts.join("")
}

export function openingTags(source, tag) {
  var tags = []
  scanOpeningTags(source, tag, function(start, nameEnd, end) {
    tags.push(source.slice(start, end))
  })
  return tags
}

// True when the text after some `<tag` opening, up to its first '>' (or the
// end of the text when there is none), matches attributePattern. Like
// `<tag\b[^>]*attributePattern`, provided the pattern cannot match '>'.
export function hasOpeningTagMatching(source, tag, attributePattern) {
  var open = openingPattern(tag)
  var from = 0
  while (from <= source.length) {
    var o = findFrom(open, source, from)
    if (!o) return false
    var nameEnd = o.index + o[0].length
    var gt = source.indexOf(">", nameEnd)
    if (attributePattern.test(source.slice(nameEnd, gt === -1 ? source.length : gt))) return true
    if (gt === -1) return false
    from = gt + 1
  }
  return false
}

var CDATA_OPEN = "<![CDATA["
var CDATA_CLOSE = "]]>"

export function stripCdata(text) {
  var value = String(text || "")
  if (value.indexOf(CDATA_OPEN) === -1) return value
  if (value.length >= CDATA_OPEN.length + CDATA_CLOSE.length
      && value.indexOf(CDATA_OPEN) === 0
      && value.lastIndexOf(CDATA_CLOSE) === value.length - CDATA_CLOSE.length) {
    return value.slice(CDATA_OPEN.length, value.length - CDATA_CLOSE.length)
  }
  var parts = []
  var from = 0
  while (true) {
    var open = value.indexOf(CDATA_OPEN, from)
    if (open === -1) break
    var close = value.indexOf(CDATA_CLOSE, open + CDATA_OPEN.length)
    if (close === -1) break
    parts.push(value.slice(from, open), value.slice(open + CDATA_OPEN.length, close))
    from = close + CDATA_CLOSE.length
  }
  parts.push(value.slice(from))
  return parts.join("")
}

// Replaces each `<[^>]+>` with a space, optionally preserving paragraph breaks
// on block-level closing/break tags.
export function stripTags(text, preserveBlocks) {
  var parts = []
  var from = 0
  var pos = 0
  var blockTagRe = preserveBlocks
    ? /^(?:br\b|\/(?:p|div|li|h[1-6]|blockquote|section|article|tr|pre)\b)/i
    : null
  while (true) {
    var lt = text.indexOf("<", pos)
    if (lt === -1) break
    var gt = text.indexOf(">", lt + 1)
    if (gt === -1) break
    if (gt === lt + 1) {
      pos = gt
      continue
    }
    var replacement = " "
    if (blockTagRe) {
      var tagInnerHead = text.slice(lt + 1, Math.min(gt, lt + 20)).trim()
      if (blockTagRe.test(tagInnerHead)) replacement = "\n\n"
    }
    parts.push(text.slice(from, lt), replacement)
    from = gt + 1
    pos = from
  }
  if (!parts.length) return text
  parts.push(text.slice(from))
  return parts.join("")
}

var NAMED_ENTITIES = {
  lt: "<",
  gt: ">",
  quot: "\"",
  apos: "'",
  amp: "&",
  nbsp: " ",
  ndash: "\u2013",
  mdash: "\u2014",
  hellip: "\u2026",
  lsquo: "\u2018",
  rsquo: "\u2019",
  ldquo: "\u201C",
  rdquo: "\u201D"
}

export function decodeEntities(text) {
  var raw = String(text || "")
  if (raw.indexOf("&") === -1) return raw
  return raw.replace(/&(?:#([0-9]{1,7})|#x([0-9a-fA-F]{1,6})|([A-Za-z]+));/g, function(match, dec, hex, name) {
    if (dec !== undefined) {
      var cp = parseInt(dec, 10)
      if (cp >= 0x20 && cp <= 0x10FFFF && !(cp >= 0xD800 && cp <= 0xDFFF)) {
        return String.fromCodePoint(cp)
      }
      return match
    }
    if (hex !== undefined) {
      var hcp = parseInt(hex, 16)
      if (hcp >= 0x20 && hcp <= 0x10FFFF && !(hcp >= 0xD800 && hcp <= 0xDFFF)) {
        return String.fromCodePoint(hcp)
      }
      return match
    }
    var mapped = NAMED_ENTITIES[name.toLowerCase()]
    return mapped !== undefined ? mapped : match
  })
}

export function stripHtml(text) {
  return stripTags(decodeEntities(stripCdata(text)), false)
    .replace(/\s+/g, " ")
    .replace(/\s+([.,!?;:])/g, "$1")
    .trim()
}

export function stripHtmlPreservingParagraphs(text) {
  return stripTags(decodeEntities(stripCdata(text)), true)
    .replace(/[ \t\f\v]+/g, " ")
    .replace(/ *\n */g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .replace(/ +([.,!?;:])/g, "$1")
    .trim()
}

export function tagInner(block, tag) {
  var source = String(block || "")
  var inner = ""
  scanElements(source, tag, { afterOpenTag: true, allowSpace: true }, function(start, contentStart, contentEnd) {
    inner = source.slice(contentStart, contentEnd)
    return false
  })
  return inner
}

export function attributeValue(tag, name) {
  var match = String(tag || "").match(new RegExp(name + "\\s*=\\s*[\"']([^\"']+)[\"']", "i"))
  return match ? match[1] : ""
}

export function getXmlAttr(attrs, name) {
  var re = new RegExp(name + "\\s*=\\s*([\"'])([\\s\\S]*?)\\1", "i")
  var m = re.exec(attrs)
  return m ? decodeEntities(m[2]).trim() : ""
}
