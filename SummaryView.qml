import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/model.mjs" as Model

Item {
  id: root

  property var store: null
  property string activeReaderCategory: "all"
  property color contentForeground: Commons.Color.foreground
  property string contentFontFamily: Style.font.family
  property var uiFont: store ? store.uiFont : Model.uiFontMetrics(Style.font.body)

  readonly property var items: store ? store.items : []
  readonly property var subscriptions: store ? store.subscriptions : []
  readonly property var readSet: store ? store.readSet : []
  readonly property int readerFontSize: store ? store.readerFontSize : 16
  readonly property real readerLineHeight: store ? store.readerLineHeight : 1.3
  readonly property string aiProvider: store ? store.aiProvider : "claude"
  readonly property bool aiAutoMarkRead: store ? store.aiAutoMarkRead : false
  readonly property bool isSummarizing: store ? store.isSummarizing : false
  readonly property string summaryText: store ? store.summaryText : ""
  readonly property string summaryError: store ? store.summaryError : ""
  readonly property var summaryMeta: store ? store.summaryMeta : null
  readonly property var summaryArticles: store ? store.summaryArticles : []
  readonly property int summarizedUnreadCount: Model.unreadCount(root.summaryArticles, root.readSet)

  // Target selection state
  // targetMode: "unread" | "source" | "dateRange"
  property string targetMode: "unread"
  property bool useReaderCategory: false
  // sourceKind: "feed" | "author"
  property string sourceKind: "feed"
  property string selectedFeedUrl: ""
  property string selectedAuthor: ""
  property string datePreset: "7d"
  property string customStartDate: Model.formatCalendarDate(Date.now() - 6 * 24 * 60 * 60 * 1000)
  property string customEndDate: Model.formatCalendarDate(Date.now())
  property bool filterUnreadOnly: false
  property bool pickerOpen: false
  property real pickerX: 0
  property real pickerY: 0
  property bool zenMode: true

  readonly property real readingWidth: root.zenMode
    ? Math.min(summaryFlick.width - Style.space(32), Math.round(root.readerFontSize * 46))
    : summaryFlick.width

  signal backRequested()
  signal openSettingsRequested()

  readonly property var feedOptions: Model.summaryFeedOptions(root.subscriptions, root.items, root.readSet)
  readonly property var authorOptions: Model.summaryAuthorOptions(root.items, root.readSet)
  readonly property var activeSourceOptions: root.sourceKind === "author" ? root.authorOptions : root.feedOptions

  readonly property string effectiveFeedUrl: {
    if (root.selectedFeedUrl) {
      for (var i = 0; i < root.feedOptions.length; i++) {
        if (root.feedOptions[i].url === root.selectedFeedUrl) return root.selectedFeedUrl
      }
    }
    return root.feedOptions.length > 0 ? root.feedOptions[0].url : ""
  }

  readonly property string effectiveFeedTitle: {
    for (var i = 0; i < root.feedOptions.length; i++) {
      if (root.feedOptions[i].url === root.effectiveFeedUrl) return root.feedOptions[i].title
    }
    return ""
  }

  readonly property string effectiveAuthor: {
    if (root.selectedAuthor) {
      for (var i = 0; i < root.authorOptions.length; i++) {
        if (root.authorOptions[i].name === root.selectedAuthor) return root.selectedAuthor
      }
    }
    return root.authorOptions.length > 0 ? root.authorOptions[0].name : ""
  }

  readonly property var selection: {
    if (root.targetMode === "unread") {
      return Model.selectSummaryArticles(root.items, {
        mode: "unread",
        category: root.useReaderCategory ? root.activeReaderCategory : "all",
        readSet: root.readSet
      })
    }
    if (root.targetMode === "source") {
      if (root.sourceKind === "author") {
        return Model.selectSummaryArticles(root.items, {
          mode: "author",
          author: root.effectiveAuthor,
          unreadOnly: root.filterUnreadOnly,
          readSet: root.readSet
        })
      }
      return Model.selectSummaryArticles(root.items, {
        mode: "feed",
        feedUrl: root.effectiveFeedUrl,
        unreadOnly: root.filterUnreadOnly,
        readSet: root.readSet
      })
    }
    return Model.selectSummaryArticles(root.items, {
      mode: "dateRange",
      preset: root.datePreset,
      startDate: root.customStartDate,
      endDate: root.customEndDate,
      unreadOnly: root.filterUnreadOnly,
      readSet: root.readSet
    })
  }

  readonly property string scopeLabel: {
    if (root.targetMode === "unread") {
      if (root.useReaderCategory && root.activeReaderCategory.toLowerCase() !== "all") {
        return "Unread in " + root.activeReaderCategory
      }
      return "All unread articles"
    }
    if (root.targetMode === "source") {
      var prefix = root.filterUnreadOnly ? "Unread · " : ""
      if (root.sourceKind === "author") {
        return prefix + "Author: " + (root.effectiveAuthor || "None")
      }
      return prefix + "Feed: " + (root.effectiveFeedTitle || "None")
    }
    var dPrefix = root.filterUnreadOnly ? "Unread · " : ""
    if (root.datePreset === "custom") {
      return dPrefix + root.customStartDate + " to " + root.customEndDate
    }
    var labels = { "1d": "Today", "3d": "Last 3 days", "7d": "Last 7 days", "30d": "Last 30 days" }
    return dPrefix + (labels[root.datePreset] || "Last 7 days")
  }

  function handleEscape() {
    if (root.pickerOpen) {
      root.pickerOpen = false
      return true
    }
    return false
  }

  function triggerSummary() {
    if (!root.store) return
    if (root.isSummarizing) {
      root.store.cancelSummary()
      return
    }
    if (root.selection.error || !root.selection.items || root.selection.items.length === 0) return
    root.pickerOpen = false
    root.store.summarizeArticles(root.selection.items, root.scopeLabel, root.selection.totalMatched)
  }

  function markSummarizedRead() {
    if (!root.store || !root.summaryArticles || root.summaryArticles.length === 0) return
    root.store.markItemsRead(root.summaryArticles)
  }

  function openOriginalArticle(article) {
    if (!article) return
    if (root.store) {
      root.store.openArticleExternallyInPlace(article)
    } else {
      var url = Model.activateUrl(article)
      if (url) Qt.openUrlExternally(url)
    }
  }

  function scrollBy(delta) {
    var maxY = Math.max(0, summaryFlick.contentHeight - summaryFlick.height)
    summaryFlick.contentY = Math.max(0, Math.min(maxY, summaryFlick.contentY + delta))
  }

  function scrollPage(direction) {
    root.scrollBy(direction * Math.round(summaryFlick.height * 0.9))
  }

  function scrollToEdge(toEnd) {
    summaryFlick.contentY = toEnd ? Math.max(0, summaryFlick.contentHeight - summaryFlick.height) : 0
  }

  onVisibleChanged: {
    if (!root.visible) {
      root.pickerOpen = false
    } else {
      root.zenMode = true
    }
  }

  onPickerOpenChanged: {
    if (root.pickerOpen) {
      var pt = sourcePickerBtn.mapToItem(root, 0, sourcePickerBtn.height + Style.space(4))
      root.pickerX = pt.x
      root.pickerY = pt.y
    }
  }

  component ModeChip: Rectangle {
    id: chip
    property string label: ""
    property bool selected: false
    signal clicked()

    implicitHeight: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
    implicitWidth: chipText.implicitWidth + Style.space(14)
    radius: Style.space(4)
    color: chip.selected
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.2)
      : (chipMouse.containsMouse
        ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.09)
        : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.04))
    border.color: chip.selected
      ? Commons.Color.accent
      : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
    border.width: 1

    Behavior on color { ColorAnimation { duration: Style.duration(80) } }

    Text {
      id: chipText
      anchors.centerIn: parent
      text: chip.label
      textFormat: Text.PlainText
      font.family: root.contentFontFamily
      font.pixelSize: root.uiFont.caption
      font.bold: chip.selected
      color: chip.selected ? Commons.Color.accent : root.contentForeground
    }

    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: chip.clicked()
    }
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: Style.space(8)

    // 1. Header Bar
    RowLayout {
      Layout.fillWidth: true
      Layout.preferredHeight: Math.max(Style.space(32), root.uiFont.subtitle + Style.space(16))
      spacing: Style.space(6)

      IconButton {
        width: Style.space(28)
        height: Style.space(28)
        icon: "󰁍"
        iconSize: root.uiFont.subtitle
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Back to reader (Esc)"
        onClicked: root.backRequested()
      }

      Text {
        Layout.fillWidth: true
        text: "AI Summary"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.subtitle
        font.bold: true
        color: root.contentForeground
      }

      // Active CLI provider badge (clickable to open Settings)
      Rectangle {
        Layout.preferredHeight: Math.max(Style.space(22), providerText.implicitHeight + Style.space(8))
        Layout.preferredWidth: providerText.implicitWidth + Style.space(12)
        radius: Style.space(4)
        color: providerHover.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
          : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12)
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.3)
        border.width: 1

        Text {
          id: providerText
          anchors.centerIn: parent
          text: root.aiProvider
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.caption
          font.bold: true
          color: Commons.Color.accent
        }

        MouseArea {
          id: providerHover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.openSettingsRequested()
        }

        Loader {
          anchors.fill: parent
          active: providerHover.containsMouse
          sourceComponent: PanelToolTip {
            visible: providerHover.containsMouse
            text: "Change AI CLI provider in Settings"
          }
        }
      }

      IconButton {
        width: Style.space(28)
        height: Style.space(28)
        icon: "󰊴"
        iconSize: root.uiFont.icon
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        iconColor: root.zenMode ? Commons.Color.accent : root.contentForeground
        tip: root.zenMode ? "Compact view (Z)" : "Zen panel view (Z)"
        onClicked: root.zenMode = !root.zenMode
      }
    }

    // 2. Target Selection Controls Card
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: controlsCol.implicitHeight + Style.space(16)
      radius: Style.space(6)
      color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.03)
      border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
      border.width: 1

      ColumnLayout {
        id: controlsCol
        anchors.fill: parent
        anchors.margins: Style.space(8)
        spacing: Style.space(8)

        // Primary Mode Selector
        Row {
          Layout.fillWidth: true
          spacing: Style.space(4)

          ModeChip {
            label: "Unread"
            selected: root.targetMode === "unread"
            onClicked: {
              root.pickerOpen = false
              root.targetMode = "unread"
            }
          }

          ModeChip {
            label: "Feed / Author"
            selected: root.targetMode === "source"
            onClicked: {
              root.pickerOpen = false
              root.targetMode = "source"
            }
          }

          ModeChip {
            label: "Date range"
            selected: root.targetMode === "dateRange"
            onClicked: {
              root.pickerOpen = false
              root.targetMode = "dateRange"
            }
          }
        }

        // Sub-controls: Unread mode (optional category scope)
        Row {
          visible: root.targetMode === "unread" && root.activeReaderCategory.toLowerCase() !== "all"
          Layout.fillWidth: true
          spacing: Style.space(4)

          ModeChip {
            label: "All categories"
            selected: !root.useReaderCategory
            onClicked: root.useReaderCategory = false
          }

          ModeChip {
            label: root.activeReaderCategory
            selected: root.useReaderCategory
            onClicked: root.useReaderCategory = true
          }
        }

        // Sub-controls: Feed / Author mode
        ColumnLayout {
          visible: root.targetMode === "source"
          Layout.fillWidth: true
          spacing: Style.space(6)

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(4)

            ModeChip {
              label: "By feed (" + root.feedOptions.length + ")"
              selected: root.sourceKind === "feed"
              onClicked: {
                root.pickerOpen = false
                root.sourceKind = "feed"
              }
            }

            ModeChip {
              label: "By author (" + root.authorOptions.length + ")"
              selected: root.sourceKind === "author"
              onClicked: {
                root.pickerOpen = false
                root.sourceKind = "author"
              }
            }

            Item { Layout.fillWidth: true }

            ModeChip {
              label: "Unread only"
              selected: root.filterUnreadOnly
              onClicked: root.filterUnreadOnly = !root.filterUnreadOnly
            }
          }

          Rectangle {
            id: sourcePickerBtn
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(Style.space(28), root.uiFont.body + Style.space(14))
            radius: Style.space(4)
            color: pickerBtnMouse.containsMouse
              ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
              : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
            border.color: root.pickerOpen
              ? Commons.Color.accent
              : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)
            border.width: 1

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              spacing: Style.space(6)

              Text {
                Layout.fillWidth: true
                text: {
                  if (root.sourceKind === "author") {
                    return root.effectiveAuthor || "No authors found in current feeds"
                  }
                  return root.effectiveFeedTitle || "No feeds with articles"
                }
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                font.bold: Boolean(root.sourceKind === "author" ? root.effectiveAuthor : root.effectiveFeedTitle)
                color: (root.sourceKind === "author" ? root.effectiveAuthor : root.effectiveFeedTitle)
                  ? root.contentForeground
                  : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.45)
              }

              Text {
                text: root.pickerOpen ? "󰅃" : "󰅀"
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.5)
              }
            }

            MouseArea {
              id: pickerBtnMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: root.activeSourceOptions.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: {
                if (root.activeSourceOptions.length > 0) {
                  root.pickerOpen = !root.pickerOpen
                }
              }
            }
          }
        }

        // Sub-controls: Date Range mode
        ColumnLayout {
          visible: root.targetMode === "dateRange"
          Layout.fillWidth: true
          spacing: Style.space(6)

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(4)

            Row {
              spacing: Style.space(4)
              Repeater {
                model: [
                  { id: "1d", label: "Today" },
                  { id: "3d", label: "3d" },
                  { id: "7d", label: "7d" },
                  { id: "30d", label: "30d" },
                  { id: "custom", label: "Custom" }
                ]
                delegate: ModeChip {
                  label: modelData.label
                  selected: root.datePreset === modelData.id
                  onClicked: root.datePreset = modelData.id
                }
              }
            }

            Item { Layout.fillWidth: true }

            ModeChip {
              label: "Unread only"
              selected: root.filterUnreadOnly
              onClicked: root.filterUnreadOnly = !root.filterUnreadOnly
            }
          }

          RowLayout {
            visible: root.datePreset === "custom"
            Layout.fillWidth: true
            spacing: Style.space(6)

            Text {
              text: "From"
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.6)
            }

            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
              radius: Style.space(4)
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
              border.color: startDateInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)
              border.width: 1

              SafeTextInput {
                id: startDateInput
                maximumLength: 10
                anchors.fill: parent
                anchors.margins: Style.space(4)
                verticalAlignment: Text.AlignVCenter
                text: root.customStartDate
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                color: root.contentForeground
                selectByMouse: true
                onTextChanged: root.customStartDate = text
                onAccepted: root.triggerSummary()
              }
            }

            Text {
              text: "To"
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.6)
            }

            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
              radius: Style.space(4)
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
              border.color: endDateInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)
              border.width: 1

              SafeTextInput {
                id: endDateInput
                maximumLength: 10
                anchors.fill: parent
                anchors.margins: Style.space(4)
                verticalAlignment: Text.AlignVCenter
                text: root.customEndDate
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                color: root.contentForeground
                selectByMouse: true
                onTextChanged: root.customEndDate = text
                onAccepted: root.triggerSummary()
              }
            }
          }
        }

        // Action Row (Match count + Auto-mark toggle + Summarize/Cancel button)
        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(8)

          Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            color: root.selection.error
              ? Commons.Color.urgent
              : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.65)
            text: {
              if (root.selection.error) return root.selection.error
              var count = root.selection.totalMatched
              if (count === 0) return "0 articles matched"
              if (root.selection.truncated) {
                return "Latest " + root.selection.items.length + " of " + count + " matched articles"
              }
              return count + (count === 1 ? " article matched" : " articles matched")
            }
          }

          ModeChip {
            label: "Auto-mark read"
            selected: root.aiAutoMarkRead
            onClicked: if (root.store) root.store.updateAiAutoMarkRead(!root.aiAutoMarkRead)
          }

          Rectangle {
            readonly property bool canRun: root.isSummarizing || (!root.selection.error && root.selection.items && root.selection.items.length > 0)
            Layout.preferredHeight: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
            Layout.preferredWidth: runBtnText.implicitWidth + Style.space(20)
            radius: Style.space(4)
            color: root.isSummarizing
              ? Commons.Color.urgent
              : (canRun ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12))
            opacity: canRun ? 1.0 : 0.45

            Text {
              id: runBtnText
              anchors.centerIn: parent
              text: root.isSummarizing ? "Cancel" : "Summarize"
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              font.bold: true
              color: Commons.Color.background
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: parent.canRun ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: if (parent.canRun) root.triggerSummary()
            }
          }
        }
      }
    }

    // 3. Summary Result / Status Area
    Rectangle {
      Layout.fillWidth: true
      Layout.fillHeight: true
      radius: Style.space(6)
      color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.02)
      border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.07)
      border.width: 1
      clip: true

      // Empty / Idle prompt
      Column {
        anchors.centerIn: parent
        width: parent.width - Style.space(32)
        spacing: Style.space(8)
        visible: !root.isSummarizing && !root.summaryText && !root.summaryError

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: "󰚩"
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.title
          color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.3)
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          text: "Pick a target above (unread, feed/author, or date range) and click Summarize."
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.body
          color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.5)
        }
      }

      Flickable {
        id: summaryFlick
        anchors.fill: parent
        anchors.margins: Style.space(10)
        visible: root.isSummarizing || Boolean(root.summaryText) || Boolean(root.summaryError)
        contentWidth: width
        contentHeight: summaryCol.implicitHeight + summaryCol.y + (root.zenMode ? Style.space(32) : Style.space(8))
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
          id: summaryCol
          x: Math.round((summaryFlick.width - width) / 2)
          y: root.zenMode ? Style.space(12) : 0
          width: root.readingWidth
          spacing: root.zenMode ? Style.space(10) : Style.space(8)

          Text {
            visible: root.isSummarizing
            width: parent.width
            wrapMode: Text.Wrap
            text: {
              var count = root.summaryMeta ? root.summaryMeta.count : 0
              return "Summarizing " + count + (count === 1 ? " article" : " articles") + " with " + root.aiProvider + "…"
            }
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.body
            font.bold: true
            color: Commons.Color.accent
          }

          Text {
            visible: Boolean(root.summaryError)
            width: parent.width
            wrapMode: Text.Wrap
            text: root.summaryError
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.body
            color: Commons.Color.urgent
          }

          RowLayout {
            visible: Boolean(root.summaryText) && root.summaryMeta !== null
            width: parent.width
            spacing: Style.space(8)

            Text {
              Layout.fillWidth: true
              wrapMode: Text.Wrap
              text: root.summaryMeta
                ? (root.summaryMeta.scopeLabel + " · " + root.summaryMeta.count + " articles · " + root.summaryMeta.provider)
                : ""
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              font.bold: true
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.55)
            }

            Rectangle {
              visible: (root.summaryArticles || []).length > 0
              Layout.preferredHeight: Math.max(Style.space(22), markReadBtnText.implicitHeight + Style.space(8))
              Layout.preferredWidth: markReadBtnText.implicitWidth + Style.space(14)
              radius: Style.space(4)
              readonly property bool hasUnread: root.summarizedUnreadCount > 0
              color: hasUnread
                ? (markReadHover.containsMouse
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.25)
                  : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14))
                : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
              border.color: hasUnread
                ? Commons.Color.accent
                : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)
              border.width: 1

              Text {
                id: markReadBtnText
                anchors.centerIn: parent
                text: parent.hasUnread
                  ? ("󰄬 Mark " + root.summarizedUnreadCount + " read (M)")
                  : "󰄬 All marked read"
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                font.bold: parent.hasUnread
                color: parent.hasUnread
                  ? Commons.Color.accent
                  : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.55)
              }

              MouseArea {
                id: markReadHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: parent.hasUnread ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (parent.hasUnread) root.markSummarizedRead()
              }
            }
          }

          Rectangle {
            visible: Boolean(root.summaryText)
            width: parent.width
            height: 1
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
          }

          Text {
            visible: Boolean(root.summaryText)
            width: parent.width
            wrapMode: Text.Wrap
            text: root.summaryText
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.readerFontSize
            lineHeight: root.readerLineHeight
            color: root.contentForeground
          }

          // Original article links at the end of the summary
          Column {
            visible: Boolean(root.summaryText) && (root.summaryArticles || []).length > 0
            width: parent.width
            topPadding: Style.space(14)
            spacing: Style.space(6)

            Rectangle {
              width: parent.width
              height: 1
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
            }

            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              Text {
                Layout.fillWidth: true
                text: "ORIGINAL ARTICLES (" + (root.summaryArticles || []).length + ")"
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                font.bold: true
                color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.5)
              }

              Text {
                visible: root.summarizedUnreadCount > 0
                text: "Mark all as read"
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                font.bold: true
                font.underline: bottomMarkHover.containsMouse
                color: Commons.Color.accent

                MouseArea {
                  id: bottomMarkHover
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.markSummarizedRead()
                }
              }
            }

            Repeater {
              model: root.summaryArticles || []
              delegate: Rectangle {
                id: sourceRow
                width: summaryCol.width
                height: Math.max(Style.space(36), sourceCol.implicitHeight + Style.space(10))
                radius: Style.space(4)
                readonly property bool isRead: Model.isRead(root.readSet, modelData)
                readonly property bool hasLink: Model.activateUrl(modelData) !== ""
                color: sourceMouse.containsMouse && hasLink
                  ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.06)
                  : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.02)
                border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.07)
                border.width: 1

                Behavior on color { ColorAnimation { duration: Style.duration(80) } }

                MouseArea {
                  id: sourceMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: sourceRow.hasLink ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onClicked: if (sourceRow.hasLink) root.openOriginalArticle(modelData)
                }

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(6)
                  spacing: Style.space(8)

                  Rectangle {
                    width: sourceRow.isRead ? Style.space(4) : Style.space(6)
                    height: width
                    radius: width / 2
                    color: sourceRow.isRead ? "transparent" : Commons.Color.accent
                    border.color: sourceRow.isRead ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.2) : "transparent"
                    border.width: 1
                  }

                  Text {
                    text: "[" + (index + 1) + "]"
                    textFormat: Text.PlainText
                    font.family: root.contentFontFamily
                    font.pixelSize: root.uiFont.caption
                    font.bold: true
                    color: Commons.Color.accent
                  }

                  Column {
                    id: sourceCol
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                      width: parent.width
                      text: modelData.title || "Untitled"
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      font.family: root.contentFontFamily
                      font.pixelSize: root.uiFont.body
                      font.bold: !sourceRow.isRead
                      font.underline: sourceMouse.containsMouse && sourceRow.hasLink
                      color: sourceRow.isRead
                        ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.55)
                        : root.contentForeground
                    }

                    Text {
                      width: parent.width
                      text: {
                        var parts = []
                        if (modelData.feedName) parts.push(modelData.feedName)
                        if (modelData.author) parts.push(modelData.author)
                        var link = Model.activateUrl(modelData)
                        if (link) parts.push(link)
                        return parts.join(" · ")
                      }
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      font.family: root.contentFontFamily
                      font.pixelSize: root.uiFont.caption
                      color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.45)
                    }
                  }

                  IconButton {
                    width: Style.space(24)
                    height: Style.space(24)
                    icon: sourceRow.isRead ? "󰄱" : "󰄬"
                    iconSize: root.uiFont.caption
                    fontFamily: root.contentFontFamily
                    foreground: root.contentForeground
                    iconColor: sourceRow.isRead
                      ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.45)
                      : Commons.Color.accent
                    tip: sourceRow.isRead ? "Mark as unread" : "Mark as read"
                    onClicked: if (root.store) root.store.toggleReadItem(modelData)
                  }

                  IconButton {
                    visible: sourceRow.hasLink
                    width: Style.space(24)
                    height: Style.space(24)
                    icon: "󰌹"
                    iconSize: root.uiFont.caption
                    fontFamily: root.contentFontFamily
                    foreground: root.contentForeground
                    iconColor: hovered ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.55)
                    tip: "Open original article in browser"
                    onClicked: root.openOriginalArticle(modelData)
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // Root-level source/author dropdown overlay
  Item {
    id: pickerOverlay
    anchors.fill: parent
    visible: root.pickerOpen
    z: 1000

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      onClicked: root.pickerOpen = false
    }

    Rectangle {
      x: Math.max(0, Math.min(root.width - width, root.pickerX))
      y: Math.max(0, Math.min(root.height - height, root.pickerY))
      width: Math.max(Style.space(180), sourcePickerBtn.width)
      height: Math.min(Style.space(220), pickerMenuCol.implicitHeight + Style.space(8))
      radius: Style.space(4)
      color: Commons.Color.background
      border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.2)
      border.width: 1
      clip: true

      Flickable {
        anchors.fill: parent
        anchors.margins: Style.space(4)
        contentHeight: pickerMenuCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: pickerMenuCol
          width: parent.width
          spacing: Style.space(2)

          Repeater {
            model: root.activeSourceOptions
            delegate: Rectangle {
              width: pickerMenuCol.width
              height: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
              radius: Style.space(3)
              readonly property bool isSelected: root.sourceKind === "author"
                ? (modelData.name === root.effectiveAuthor)
                : (modelData.url === root.effectiveFeedUrl)
              color: optMouse.containsMouse
                ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
                : (isSelected ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14) : "transparent")

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(6)
                anchors.rightMargin: Style.space(6)
                spacing: Style.space(6)

                Text {
                  Layout.fillWidth: true
                  text: root.sourceKind === "author" ? modelData.name : modelData.title
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  font.family: root.contentFontFamily
                  font.pixelSize: root.uiFont.caption
                  font.bold: isSelected
                  color: isSelected ? Commons.Color.accent : root.contentForeground
                }

                Text {
                  text: String(modelData.count)
                  textFormat: Text.PlainText
                  font.family: root.contentFontFamily
                  font.pixelSize: root.uiFont.caption
                  color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.5)
                }
              }

              MouseArea {
                id: optMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (root.sourceKind === "author") root.selectedAuthor = modelData.name
                  else root.selectedFeedUrl = modelData.url
                  root.pickerOpen = false
                }
              }
            }
          }
        }
      }
    }
  }
}
