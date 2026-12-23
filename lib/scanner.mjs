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

// Tags that only style text inside a block; they add no space of their own,
// so "foo<b>bar</b>" stays "foobar" as the page shows it.
var INLINE_TAGS = /^(?:a|abbr|b|bdi|bdo|cite|code|data|del|dfn|em|font|i|ins|kbd|mark|q|s|samp|small|span|strong|sub|sup|time|tt|u|var|wbr)$/
// Tags that end the current block without a layout of their own.
var BLOCK_TAGS = /^(?:p|div|section|article|main|header|figure|figcaption|table|thead|tbody|tfoot|tr|caption|dl|dt|dd|address|details|summary|form|fieldset|center|hgroup|picture|video|audio|iframe)$/
// A paragraph line that would read as layout syntax gets a leading "\".
var LAYOUT_PREFIX = /^(?:#{1,6} |[-*•] |\d+[.)] |>|```|---$|\[Image[:\]]|\\)/
// Deepest list nesting that gets its own indent. Each item line repeats its
// indent, so unbounded depth makes a page of N "<ul>" then N "<li>x" emit
// N² spaces: 72 KB of HTML became 128 MB of text.
export var MAX_LIST_DEPTH = 8

// The readable structure of an HTML fragment as plain text, one block per
// paragraph, so the reader can lay the article out like the original page:
//   "## Title"        heading (level 1-6)
//   "- item", "3. x"  list item, two spaces of indent per nesting level;
//                     an indented line without a marker continues the item
//   "> text"          block quote (its content stays plain text)
//   "```" ... "```"   preformatted code, kept verbatim
//   "---"             horizontal rule
//   "[Image: alt]"    an image with alt text (the image itself never loads)
//   anything else     a paragraph; "\" escapes a line that looks like syntax
// Blocks are separated by a blank line. It is still plain text: no URL or
// markup survives, and articleBlocks() turns it into blocks for display.
// Scans forward only, like stripTags, so unclosed tags stay linear. With
// maxLength, scanning stops once the text reaches it, so the caller's cap
// bounds the work and memory, not only the returned text.
export function htmlToReadableBlocks(html, maxLength) {
  var text = stripCdata(html)
  var limit = maxLength > 0 ? maxLength : Infinity
  var out = []
  var outLength = 0
  var cur = ""
  var kind = "p"              // p | h | li | licont | pre
  var level = 0               // heading level
  var marker = ""             // list marker for the open item
  var lists = []              // [{ ordered, n }]
  var openItems = 0
  var quoteDepth = 0
  var rowHasCell = false

  function itemDepth() { return Math.min(MAX_LIST_DEPTH, Math.max(1, lists.length)) }
  function defaultKind() { return openItems > 0 ? "licont" : "p" }
  function cleanLine(line) {
    return line.replace(/[ \t\f\v\r]+/g, " ").trim().replace(/ +([.,!?;:])/g, "$1")
  }
  function emit(lines) {
    if (quoteDepth > 0) lines = lines.map(function(l) { return "> " + l })
    push(lines.join("\n"))
  }
  function push(block) {
    out.push(block)
    outLength += block.length + 2
  }
  function flush() {
    rowHasCell = false
    if (kind === "pre") {
      var code = cur.replace(/^\s*\n/, "").replace(/\s+$/, "")
      cur = ""
      kind = defaultKind()
      if (code) emit(["```"].concat(code.split("\n").map(function(l) { return l === "```" ? " ```" : l }), ["```"]))
      return
    }
    var lines = cur.split("\n").map(cleanLine).filter(function(l) { return l !== "" })
    cur = ""
    // An item whose text sits in a nested <p> keeps its marker for that text.
    if (!lines.length) { if (kind !== "li") kind = defaultKind(); return }
    if (quoteDepth > 0) {
      if (kind === "li") lines[0] = "• " + lines[0]
      emit(lines)
    } else if (kind === "h") {
      emit(["######".slice(0, level) + " " + lines.join(" ")])
    } else if (kind === "li" || kind === "licont") {
      var indent = "  ".repeat(itemDepth() - 1)
      emit(lines.map(function(l, i) {
        return kind === "li" && i === 0 ? indent + marker + " " + l : indent + "  " + l
      }))
    } else {
      emit(lines.map(function(l) { return LAYOUT_PREFIX.test(l) ? "\\" + l : l }))
    }
    kind = defaultKind()
  }
  function addText(raw) {
    if (!raw) return
    var decoded = decodeEntities(raw)
    cur += kind === "pre" ? decoded : decoded.replace(/\s+/g, " ")
  }

  var pos = 0
  var from = 0
  while (outLength + cur.length < limit) {
    var lt = text.indexOf("<", pos)
    if (lt === -1) break
    var gt = text.indexOf(">", lt + 1)
    if (gt === -1) break
    if (gt === lt + 1) { pos = gt; continue }
    addText(text.slice(from, lt))
    from = gt + 1
    pos = from
    var tag = text.slice(lt, gt + 1)
    var m = /^<(\/?)([a-zA-Z][a-zA-Z0-9]*)/.exec(tag)
    if (!m) { if (kind !== "pre") cur += " "; continue }
    var closing = m[1] === "/"
    var name = m[2].toLowerCase()
    if (INLINE_TAGS.test(name)) continue
    var hm = /^h([1-6])$/.exec(name)
    if (kind === "pre" && !(name === "pre" && closing)) {
      if (name === "br") cur += "\n"
      continue
    }
    if (hm) {
      flush()
      if (!closing) { kind = "h"; level = Number(hm[1]) }
    } else if (name === "br") {
      cur += "\n"
    } else if (name === "ul" || name === "ol") {
      flush()
      if (closing) {
        lists.pop()
        openItems = Math.min(openItems, lists.length)
      } else {
        var start = parseInt(attributeValue(tag, "start"), 10)
        lists.push({ ordered: name === "ol", n: isFinite(start) ? start - 1 : 0 })
      }
      kind = defaultKind()
    } else if (name === "li") {
      flush()
      if (closing) {
        openItems = Math.max(0, openItems - 1)
        kind = defaultKind()
      } else {
        var list = lists[lists.length - 1]
        openItems = Math.min(openItems + 1, Math.max(1, lists.length))
        marker = list && list.ordered ? (++list.n) + "." : "-"
        kind = "li"
      }
    } else if (name === "blockquote") {
      flush()
      quoteDepth = Math.max(0, quoteDepth + (closing ? -1 : 1))
    } else if (name === "pre") {
      flush()
      if (!closing) kind = "pre"
    } else if (name === "hr") {
      flush()
      push("---")
    } else if (name === "img") {
      var alt = cleanLine(decodeEntities(attributeValue(tag, "alt")))
      if (alt) { flush(); emit(["[Image: " + alt.replace(/\]/g, ")") + "]"]) }
    } else if (name === "td" || name === "th") {
      if (!closing && rowHasCell) cur += " | "
      else cur += " "
      if (!closing) rowHasCell = true
    } else if (BLOCK_TAGS.test(name)) {
      flush()
    } else {
      cur += " "
    }
  }
  if (outLength + cur.length < limit) addText(text.slice(from))
  flush()
  return out.join("\n\n")
}

// The readable structure of a feed's HTML content field (RSS
// <content:encoded>/<description>, Atom <content>/<summary>). The field holds
// HTML in a CDATA section, as XML-escaped text (`&lt;p&gt;`), or, for Atom
// type="xhtml", as raw markup; each is turned back into HTML once before the
// layout is read, so escaped markup is not shown as text.
export function feedContentBlocks(inner, maxLength) {
  var value = String(inner || "")
  if (value.indexOf(CDATA_OPEN) !== -1) value = stripCdata(value)
  else if (value.indexOf("<") === -1) value = decodeEntities(value)
  return htmlToReadableBlocks(value, maxLength)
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
