import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/model.mjs" as Model

Item {
  id: root

  property var item: ({})
  property string fullText: ""
  property bool isFetchingFull: false
  property string fetchStatus: ""
  property int readerFontSize: 16
  property real readerLineHeight: 1.3
  property bool zenMode: false
  property bool isRead: false
  property bool hasPrevUnread: false
  property bool hasNextUnread: false
  property color contentForeground: Commons.Color.foreground
  property string contentFontFamily: Style.font.family
  property var uiFont: Model.uiFontMetrics(Style.font.body)

  signal backRequested()
  signal openExternalRequested()
  signal fetchFullRequested()
  signal readerPreferencesChanged(int fontSize, real lineHeight)
  signal toggleReadRequested()
  signal prevUnreadRequested()
  signal nextUnreadRequested()

  readonly property color mutedColor: Qt.rgba(contentForeground.r, contentForeground.g, contentForeground.b, 0.55)
  readonly property bool hasReadableText: String(root.fullText || (root.item && root.item.excerpt) || "").trim() !== ""
  readonly property string articleText: {
    var text = String(root.fullText || (root.item && root.item.excerpt) || "").trim()
    return text || "This feed item does not include readable article text. Open it in your browser to read the full article."
  }
  // The fetched article, or else the feed's own content, keeps the original
  // block layout. A leading heading that repeats the title is dropped, since
  // the title is already shown above the body.
  readonly property var articleBlocks: {
    var blocks = root.hasReadableText ? Model.articleBlocks(root.articleText) : []
    var title = String((root.item && root.item.title) || "").trim().toLowerCase()
    if (blocks.length && blocks[0].type === "heading" && blocks[0].text.trim().toLowerCase() === title) blocks = blocks.slice(1)
    return blocks.length ? blocks : [{ type: "paragraph", text: root.articleText }]
  }
  readonly property int bodyFontSize: root.zenMode ? root.readerFontSize + 1 : root.readerFontSize
  readonly property real bodyLineHeight: root.zenMode ? Math.max(root.readerLineHeight, 1.5) : root.readerLineHeight
  readonly property color bodyColor: root.zenMode
    ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.9)
    : root.contentForeground
  readonly property int readingMinutes: root.hasReadableText ? Model.readingMinutes(root.articleText) : 0
  readonly property string metaText: {
    var parts = []
    if (root.item && root.item.feedName) parts.push(root.item.feedName)
    var rel = root.item ? Model.relativeTime(root.item.pubDateMs) : ""
    if (rel) parts.push(rel)
    if (root.readingMinutes > 0) parts.push(root.readingMinutes + " min read")
    if (root.fullText) parts.push("Full article")
    return parts.join(" · ")
  }
  // Zen mode caps the measure at roughly 65-75 characters so long lines stay
  // easy to track on wide screens.
  readonly property real readingWidth: root.zenMode
    ? Math.min(articleFlick.width - Style.space(32), Math.round(root.readerFontSize * 38))
    : articleFlick.width

  function scrollBy(delta) {
    var maxY = Math.max(0, articleFlick.contentHeight - articleFlick.height)
    articleFlick.contentY = Math.max(0, Math.min(maxY, articleFlick.contentY + delta))
  }

  function scrollLine(direction) {
    root.scrollBy(direction * Math.round(root.readerFontSize * root.readerLineHeight * 3))
  }

  function scrollPage(direction) {
    root.scrollBy(direction * Math.round(articleFlick.height * 0.9))
  }

  function scrollToEdge(toEnd) {
    articleFlick.contentY = toEnd ? Math.max(0, articleFlick.contentHeight - articleFlick.height) : 0
  }

  onItemChanged: articleFlick.contentY = 0

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background
  }

  Item {
    id: headerBar
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    height: Style.space(32)
    z: 1
    // In zen mode the controls recede until the pointer reaches them.
    opacity: root.zenMode && !headerHover.hovered ? 0.3 : 1.0

    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

    HoverHandler {
      id: headerHover
    }

    Row {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)

      IconButton {
        width: Style.space(28)
        height: Style.space(28)
        icon: "󰁍"
        iconSize: root.uiFont.subtitle
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Back to list (Esc)"
        onClicked: root.backRequested()
      }

      IconButton {
        visible: root.zenMode
        icon: "󰅃"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        active: root.hasPrevUnread
        opacity: active ? 1.0 : 0.35
        tip: root.hasPrevUnread ? "Previous unread article (P)" : "No previous unread article"
        onClicked: root.prevUnreadRequested()
      }

      IconButton {
        visible: root.zenMode
        icon: "󰅀"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        active: root.hasNextUnread
        opacity: active ? 1.0 : 0.35
        tip: root.hasNextUnread ? "Next unread article (N)" : "No more unread articles"
        onClicked: root.nextUnreadRequested()
      }

      Text {
        visible: !root.zenMode
        anchors.verticalCenter: parent.verticalCenter
        text: "Article"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.subtitle
        font.bold: true
        color: root.contentForeground
      }
    }

    Row {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(3)

      IconButton {
        icon: root.isFetchingFull ? "󰑐" : "󰜎"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        iconColor: root.isFetchingFull ? Commons.Color.accent : root.contentForeground
        active: !root.isFetchingFull
        tip: root.isFetchingFull ? "Fetching full article…" : "Fetch full article (F)"
        onClicked: root.fetchFullRequested()
      }

      IconButton {
        icon: "A-"
        iconSize: root.uiFont.caption
        iconBold: true
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Smaller text (-) · " + root.readerFontSize + "px"
        onClicked: root.readerPreferencesChanged(root.readerFontSize - 1, root.readerLineHeight)
      }

      IconButton {
        icon: "A+"
        iconSize: root.uiFont.caption
        iconBold: true
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Larger text (+) · " + root.readerFontSize + "px"
        onClicked: root.readerPreferencesChanged(root.readerFontSize + 1, root.readerLineHeight)
      }

      IconButton {
        icon: "󰉢"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Line spacing · " + root.readerLineHeight.toFixed(1) + "×"
        onClicked: root.readerPreferencesChanged(root.readerFontSize, root.readerLineHeight >= 1.8 ? 1.1 : root.readerLineHeight + 0.1)
      }

      IconButton {
        icon: "󰊴"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        iconColor: root.zenMode ? Commons.Color.accent : root.contentForeground
        tip: root.zenMode ? "Exit zen mode (Z)" : "Zen mode: full-screen reading (Z)"
        onClicked: root.zenMode = !root.zenMode
      }

      IconButton {
        icon: root.isRead ? "󰄱" : "󰄬"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        iconColor: root.isRead ? root.mutedColor : Commons.Color.accent
        tip: root.isRead ? "Mark as unread (M)" : "Mark as read (M)"
        onClicked: root.toggleReadRequested()
      }

      IconButton {
        icon: "󰌹"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Open in browser (O)"
        onClicked: root.openExternalRequested()
      }
    }
  }

  // Reading progress (zen mode only)
  Rectangle {
    id: progressTrack
    visible: root.zenMode && articleFlick.contentHeight > articleFlick.height
    anchors.top: headerBar.bottom
    anchors.topMargin: Style.space(4)
    anchors.left: parent.left
    anchors.right: parent.right
    height: 2
    radius: 1
    color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.06)

    Rectangle {
      height: parent.height
      radius: parent.radius
      color: Commons.Color.accent
      width: {
        var range = articleFlick.contentHeight - articleFlick.height
        if (range <= 0) return parent.width
        return parent.width * Math.max(0, Math.min(1, articleFlick.contentY / range))
      }
    }
  }

  Flickable {
    id: articleFlick
    anchors.top: headerBar.bottom
    anchors.topMargin: root.zenMode ? Style.space(8) : Style.space(10)
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    clip: true
    contentWidth: width
    contentHeight: articleColumn.implicitHeight + articleColumn.y + (root.zenMode ? Style.space(48) : Style.space(8))
    boundsBehavior: Flickable.StopAtBounds

    Column {
      id: articleColumn
      x: Math.round((articleFlick.width - width) / 2)
      y: root.zenMode ? Style.space(28) : 0
      width: root.readingWidth
      spacing: root.zenMode ? Style.space(14) : Style.space(10)

      // Zen mode: metadata sits above the title as a quiet kicker.
      Text {
        visible: root.zenMode && text !== ""
        width: parent.width
        text: root.metaText
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: Math.max(10, root.readerFontSize - 4)
        font.letterSpacing: 0.4
        color: root.mutedColor
      }

      Text {
        width: parent.width
        text: (root.item && root.item.title) ? root.item.title : "Untitled"
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        lineHeight: root.zenMode ? 1.15 : 1.0
        font.family: root.contentFontFamily
        font.pixelSize: root.zenMode ? Math.round(root.readerFontSize * 1.6) : root.readerFontSize + 4
        font.bold: true
        color: root.contentForeground
      }

      Text {
        visible: !root.zenMode
        width: parent.width
        text: root.metaText
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: Math.max(10, root.readerFontSize - 4)
        color: root.mutedColor
      }

      Text {
        visible: root.isFetchingFull
        width: parent.width
        text: "Fetching full article…"
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: Math.max(10, root.readerFontSize - 3)
        color: Commons.Color.accent
      }

      Text {
        visible: root.fetchStatus === "error"
        width: parent.width
        text: "Could not fetch the full article. You can still open it in your browser."
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: Math.max(10, root.readerFontSize - 3)
        color: Commons.Color.urgent
      }

      Rectangle {
        width: root.zenMode ? Style.space(40) : parent.width
        height: root.zenMode ? 2 : 1
        radius: height / 2
        color: root.zenMode
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.6)
          : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
      }

      // The body, laid out block by block the way the original page arranges
      // it: headings, lists, quotes, code, rules, and image alt text. Every
      // block is plain text; nothing from the page loads or links.
      Column {
        id: articleBody
        width: parent.width

        Repeater {
          model: root.articleBlocks

          delegate: Item {
            id: blockItem
            required property var modelData
            required property int index
            readonly property string kind: modelData.type
            readonly property var prev: index > 0 ? root.articleBlocks[index - 1] : null
            readonly property real gap: index === 0 ? 0
              : kind === "heading" ? Math.round(root.bodyFontSize * (modelData.level <= 2 ? 1.7 : 1.3))
              : (kind === "list" && prev && prev.type === "list") ? Math.round(root.bodyFontSize * 0.35)
              : Math.round(root.bodyFontSize * 0.9)
            readonly property real indent: kind === "list" ? Math.round(root.bodyFontSize * 1.5 * modelData.depth)
              : kind === "quote" ? Math.round(root.bodyFontSize * 1.1)
              : 0
            readonly property real pad: kind === "code" ? Math.round(root.bodyFontSize * 0.75) : 0

            width: articleBody.width
            height: kind === "rule"
              ? gap + Math.round(root.bodyFontSize * 1.6)
              : gap + blockText.implicitHeight + pad * 2

            Rectangle {
              visible: blockItem.kind === "code"
              y: blockItem.gap
              width: parent.width
              height: blockText.implicitHeight + blockItem.pad * 2
              radius: 6
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.06)
            }

            Rectangle {
              visible: blockItem.kind === "quote"
              y: blockItem.gap
              width: 3
              height: blockText.implicitHeight
              radius: 1.5
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.6)
            }

            Rectangle {
              visible: blockItem.kind === "rule"
              anchors.horizontalCenter: parent.horizontalCenter
              y: blockItem.gap + Math.round(root.bodyFontSize * 0.8)
              width: Math.min(parent.width, root.bodyFontSize * 8)
              height: 1
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.2)
            }

            // List marker, hung in the indent so wrapped lines align with the text.
            Text {
              visible: blockItem.kind === "list" && text !== ""
              x: blockItem.indent - implicitWidth - Math.round(root.bodyFontSize * 0.45)
              y: blockItem.gap
              text: blockItem.kind === "list" ? (blockItem.modelData.marker || "") : ""
              textFormat: Text.PlainText
              lineHeight: root.bodyLineHeight
              font.family: root.contentFontFamily
              font.pixelSize: root.bodyFontSize
              color: root.mutedColor
            }

            Text {
              id: blockText
              visible: blockItem.kind !== "rule"
              x: blockItem.indent + blockItem.pad
              y: blockItem.gap + blockItem.pad
              width: parent.width - x - blockItem.pad
              text: blockItem.kind === "image"
                ? "󰋩  " + blockItem.modelData.text
                : blockItem.modelData.text
              textFormat: Text.PlainText
              wrapMode: blockItem.kind === "code" ? Text.WrapAnywhere : Text.Wrap
              lineHeight: blockItem.kind === "heading" || blockItem.kind === "code" ? 1.2 : root.bodyLineHeight
              font.family: blockItem.kind === "code" ? "monospace" : root.contentFontFamily
              font.pixelSize: {
                if (blockItem.kind === "heading") {
                  var scale = [1.45, 1.3, 1.15][blockItem.modelData.level - 1] || 1.05
                  return Math.round(root.bodyFontSize * scale)
                }
                if (blockItem.kind === "code") return Math.round(root.bodyFontSize * 0.88)
                if (blockItem.kind === "image") return Math.max(10, root.bodyFontSize - 2)
                return root.bodyFontSize
              }
              font.bold: blockItem.kind === "heading"
              font.italic: blockItem.kind === "quote" || blockItem.kind === "image"
              color: blockItem.kind === "quote" || blockItem.kind === "image" ? root.mutedColor : root.bodyColor
            }
          }
        }
      }

      // End-of-article marker with a way out to the source.
      Column {
        visible: root.zenMode
        width: parent.width
        topPadding: Style.space(20)
        spacing: Style.space(10)

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: "· · ·"
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.readerFontSize
          color: root.mutedColor
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: "Read the original in your browser 󰌹"
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: Math.max(10, root.readerFontSize - 3)
          font.underline: endLinkMouse.containsMouse
          color: endLinkMouse.containsMouse ? Commons.Color.accent : root.mutedColor

          MouseArea {
            id: endLinkMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openExternalRequested()
          }
        }

        Text {
          visible: root.hasNextUnread
          anchors.horizontalCenter: parent.horizontalCenter
          text: "Next unread article 󰁔"
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: Math.max(10, root.readerFontSize - 3)
          font.underline: nextUnreadMouse.containsMouse
          color: nextUnreadMouse.containsMouse ? Commons.Color.accent : root.mutedColor

          MouseArea {
            id: nextUnreadMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.nextUnreadRequested()
          }
        }
      }
    }
  }
}
