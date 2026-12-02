import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/model.mjs" as Model

Item {
  id: root

  property var store: null
  property color contentForeground: Commons.Color.foreground
  property string contentFontFamily: Style.font.family
  property var uiFont: store ? store.uiFont : Model.uiFontMetrics(Style.font.body)

  readonly property var subscriptions: store ? store.subscriptions : []
  readonly property int pollIntervalMinutes: store ? store.pollIntervalMinutes : 15
  readonly property int maxItemsPerFeed: store ? store.maxItemsPerFeed : 10
  readonly property int itemsPerPage: store ? store.itemsPerPage : 10
  readonly property int retentionDays: store ? store.retentionDays : 30
  readonly property string barSection: store ? store.barSection : "right"
  readonly property bool unreadOnlyDefault: store ? store.unreadOnlyDefault : false
  readonly property int uiFontSize: store ? store.uiFontSize : Model.uiFontSize(Style.font.body)
  readonly property int readerFontSize: store ? store.readerFontSize : 16
  readonly property real readerLineHeight: store ? store.readerLineHeight : 1.3
  readonly property string aiProvider: store ? store.aiProvider : "claude"
  readonly property string aiLanguage: store ? store.aiLanguage : "auto"
  readonly property string aiModel: store ? store.aiModel : ""
  readonly property string shareStatus: store ? store.shareStatus : ""
  readonly property real rowHeight: Math.max(Style.space(38), root.uiFont.body + Style.space(24))

  signal backRequested()
  signal manageSubscriptionsRequested()
  signal importOpmlRequested()
  signal exportOpmlRequested()

  function saveSetting(overrides) {
    if (!root.store) return
    var opts = overrides || {}
    root.store.saveConfig(
      root.subscriptions,
      opts.pollIntervalMinutes !== undefined ? opts.pollIntervalMinutes : root.pollIntervalMinutes,
      opts.maxItemsPerFeed !== undefined ? opts.maxItemsPerFeed : root.maxItemsPerFeed,
      opts.itemsPerPage !== undefined ? opts.itemsPerPage : root.itemsPerPage,
      root.barSection,
      opts.unreadOnlyDefault !== undefined ? opts.unreadOnlyDefault : root.unreadOnlyDefault,
      opts.retentionDays !== undefined ? opts.retentionDays : root.retentionDays
    )
  }

  component SettingsActionRow: Rectangle {
    id: actionRow
    property string icon: ""
    property string label: ""
    property real cornerRadius: 0
    signal triggered()

    width: parent ? parent.width : 0
    height: root.rowHeight
    radius: cornerRadius
    color: rowMouse.containsMouse
      ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
      : "transparent"

    Behavior on color { ColorAnimation { duration: Style.duration(80) } }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(14)
      anchors.rightMargin: Style.space(14)
      spacing: Style.space(10)

      Text {
        text: actionRow.icon
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.body
        color: Commons.Color.accent
      }

      Text {
        Layout.fillWidth: true
        text: actionRow.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.body
        color: root.contentForeground
      }

      Text {
        text: "󰅂"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.caption
        color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
      }
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: actionRow.triggered()
    }
  }

  component SegmentedSettingRow: Item {
    id: segRow
    property string label: ""
    property var choices: []
    property int currentValue: 0
    property string unitSuffix: ""
    signal selected(int value)

    width: parent ? parent.width : 0
    height: root.rowHeight

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(14)
      anchors.rightMargin: Style.space(14)
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        text: segRow.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.body
        color: root.contentForeground
      }

      Row {
        spacing: Style.space(4)
        Repeater {
          model: segRow.choices
          Rectangle {
            width: Math.max(Style.space(34), choiceText.implicitWidth + Style.space(12))
            height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
            radius: Style.space(4)
            readonly property bool isCurrent: segRow.currentValue === modelData
            color: isCurrent
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.2)
              : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
            border.color: isCurrent ? Commons.Color.accent : "transparent"
            border.width: 1

            Text {
              id: choiceText
              anchors.centerIn: parent
              text: String(modelData) + segRow.unitSuffix
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              font.bold: parent.isCurrent
              color: parent.isCurrent ? Commons.Color.accent : root.contentForeground
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: segRow.selected(modelData)
            }
          }
        }
      }
    }
  }

  component StepperSettingRow: Item {
    id: stepRow
    property string label: ""
    property int value: 12
    property int minValue: 10
    property int maxValue: 24
    property string unitSuffix: "px"
    signal valueChangedRequested(int nextValue)

    width: parent ? parent.width : 0
    height: root.rowHeight

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(14)
      anchors.rightMargin: Style.space(14)
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        text: stepRow.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.body
        color: root.contentForeground
      }

      Row {
        spacing: Style.space(6)

        Rectangle {
          width: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
          height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
          radius: Style.space(4)
          readonly property bool enabledStep: stepRow.value > stepRow.minValue
          color: minusMouse.containsMouse && enabledStep
            ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)
            : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
          border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
          border.width: 1
          opacity: enabledStep ? 1.0 : 0.35

          Text {
            anchors.centerIn: parent
            text: "A-"
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            font.bold: true
            color: root.contentForeground
          }

          MouseArea {
            id: minusMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: parent.enabledStep ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (parent.enabledStep) stepRow.valueChangedRequested(stepRow.value - 1)
          }
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(Style.space(36), valueLabel.implicitWidth)
          id: valueLabel
          horizontalAlignment: Text.AlignHCenter
          text: String(stepRow.value) + stepRow.unitSuffix
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.caption
          font.bold: true
          color: Commons.Color.accent
        }

        Rectangle {
          width: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
          height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
          radius: Style.space(4)
          readonly property bool enabledStep: stepRow.value < stepRow.maxValue
          color: plusMouse.containsMouse && enabledStep
            ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)
            : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
          border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
          border.width: 1
          opacity: enabledStep ? 1.0 : 0.35

          Text {
            anchors.centerIn: parent
            text: "A+"
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            font.bold: true
            color: root.contentForeground
          }

          MouseArea {
            id: plusMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: parent.enabledStep ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (parent.enabledStep) stepRow.valueChangedRequested(stepRow.value + 1)
          }
        }
      }
    }
  }

  component RowDivider: Rectangle {
    width: parent ? parent.width : 0
    height: 1
    color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.06)
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: Style.space(12)

    // Header Bar
    RowLayout {
      Layout.fillWidth: true
      Layout.preferredHeight: Math.max(Style.space(32), root.uiFont.subtitle + Style.space(16))
      spacing: Style.space(8)

      IconButton {
        width: Style.space(28)
        height: Style.space(28)
        icon: "󰁍"
        iconSize: root.uiFont.subtitle
        fontFamily: root.contentFontFamily
        foreground: root.contentForeground
        tip: "Back (Esc)"
        onClicked: root.backRequested()
      }

      Text {
        Layout.fillWidth: true
        text: "Settings"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.subtitle
        font.bold: true
        color: root.contentForeground
      }
    }

    // Status Banner (if import or export result present)
    Rectangle {
      visible: Boolean(root.shareStatus)
      Layout.fillWidth: true
      Layout.preferredHeight: Math.max(Style.space(30), root.uiFont.caption + Style.space(16))
      radius: Style.space(4)
      color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12)
      border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.25)
      border.width: 1

      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(6)

        Text {
          text: "󰄬"
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.caption
          font.bold: true
          color: Commons.Color.accent
        }

        Text {
          Layout.fillWidth: true
          text: root.shareStatus
          elide: Text.ElideRight
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.caption
          font.bold: true
          color: root.contentForeground
        }
      }
    }

    // Scrollable Settings Groups
    Flickable {
      Layout.fillWidth: true
      Layout.fillHeight: true
      contentWidth: width
      contentHeight: settingsColumn.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      clip: true

      Column {
        id: settingsColumn
        width: parent.width
        spacing: Style.space(14)

        // 1. Group: SUBSCRIPTIONS
        Column {
          width: parent.width
          spacing: Style.space(6)

          Row {
            width: parent.width
            spacing: Style.space(6)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "SUBSCRIPTIONS"
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              font.bold: true
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
            }

            Rectangle {
              height: Math.max(Style.space(16), subBadgeText.implicitHeight + Style.space(4))
              width: subBadgeText.implicitWidth + Style.space(8)
              radius: height / 2
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.15)

              Text {
                id: subBadgeText
                anchors.centerIn: parent
                text: String((root.subscriptions || []).length)
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                font.bold: true
                color: Commons.Color.accent
              }
            }
          }

          Rectangle {
            width: parent.width
            height: subCardCol.implicitHeight
            radius: Style.space(6)
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.03)
            border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
            border.width: 1

            Column {
              id: subCardCol
              width: parent.width

              SettingsActionRow {
                icon: "󰑫"
                label: "Manage feeds"
                cornerRadius: Style.space(6)
                onTriggered: root.manageSubscriptionsRequested()
              }

              RowDivider {}

              SettingsActionRow {
                icon: "󰉋"
                label: "Import OPML file"
                onTriggered: root.importOpmlRequested()
              }

              RowDivider {}

              SettingsActionRow {
                icon: "󰜎"
                label: "Export OPML file"
                cornerRadius: Style.space(6)
                onTriggered: root.exportOpmlRequested()
              }
            }
          }
        }

        // 2. Group: APPEARANCE (Font Sizes)
        Column {
          width: parent.width
          spacing: Style.space(6)

          Text {
            text: "APPEARANCE"
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            font.bold: true
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
          }

          Rectangle {
            width: parent.width
            height: appearanceCardCol.implicitHeight
            radius: Style.space(6)
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.03)
            border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
            border.width: 1

            Column {
              id: appearanceCardCol
              width: parent.width

              StepperSettingRow {
                label: "Plugin font size"
                value: root.uiFontSize
                minValue: Model.MIN_UI_FONT_SIZE
                maxValue: Model.MAX_UI_FONT_SIZE
                onValueChangedRequested: function(next) {
                  if (root.store) root.store.updateUiFontSize(next)
                }
              }

              RowDivider {}

              StepperSettingRow {
                label: "Article font size"
                value: root.readerFontSize
                minValue: 12
                maxValue: 24
                onValueChangedRequested: function(next) {
                  if (root.store) root.store.updateReaderPreferences(next, root.readerLineHeight)
                }
              }
            }
          }
        }

        // 3. Group: AI SUMMARY
        Column {
          width: parent.width
          spacing: Style.space(6)

          Text {
            text: "AI SUMMARY"
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            font.bold: true
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
          }

          Rectangle {
            width: parent.width
            height: aiCardCol.implicitHeight
            radius: Style.space(6)
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.03)
            border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
            border.width: 1

            Column {
              id: aiCardCol
              width: parent.width

              // CLI Provider row
              Item {
                width: parent.width
                height: root.rowHeight

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(14)
                  anchors.rightMargin: Style.space(14)
                  spacing: Style.space(8)

                  Text {
                    Layout.fillWidth: true
                    text: "CLI provider"
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: root.contentFontFamily
                    font.pixelSize: root.uiFont.body
                    color: root.contentForeground
                  }

                  Row {
                    spacing: Style.space(4)
                    Repeater {
                      model: ["claude", "codex", "opencode"]
                      Rectangle {
                        width: Math.max(Style.space(48), provText.implicitWidth + Style.space(12))
                        height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
                        radius: Style.space(4)
                        readonly property bool isCurrent: root.aiProvider === modelData
                        color: isCurrent
                          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.2)
                          : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
                        border.color: isCurrent ? Commons.Color.accent : "transparent"
                        border.width: 1

                        Text {
                          id: provText
                          anchors.centerIn: parent
                          text: modelData
                          textFormat: Text.PlainText
                          font.family: root.contentFontFamily
                          font.pixelSize: root.uiFont.caption
                          font.bold: parent.isCurrent
                          color: parent.isCurrent ? Commons.Color.accent : root.contentForeground
                        }

                        MouseArea {
                          anchors.fill: parent
                          cursorShape: Qt.PointingHandCursor
                          onClicked: if (root.store) root.store.updateAiPreferences(modelData, root.aiLanguage, root.aiModel)
                        }
                      }
                    }
                  }
                }
              }

              RowDivider {}

              // Summary Language row
              Item {
                width: parent.width
                height: root.rowHeight

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(14)
                  anchors.rightMargin: Style.space(14)
                  spacing: Style.space(8)

                  Text {
                    Layout.fillWidth: true
                    text: "Summary language"
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: root.contentFontFamily
                    font.pixelSize: root.uiFont.body
                    color: root.contentForeground
                  }

                  Row {
                    spacing: Style.space(4)
                    Repeater {
                      model: [
                        { id: "auto", label: "Auto" },
                        { id: "zh-TW", label: "繁體中文" },
                        { id: "en", label: "English" }
                      ]
                      Rectangle {
                        width: Math.max(Style.space(44), langText.implicitWidth + Style.space(12))
                        height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
                        radius: Style.space(4)
                        readonly property bool isCurrent: root.aiLanguage === modelData.id
                        color: isCurrent
                          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.2)
                          : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
                        border.color: isCurrent ? Commons.Color.accent : "transparent"
                        border.width: 1

                        Text {
                          id: langText
                          anchors.centerIn: parent
                          text: modelData.label
                          textFormat: Text.PlainText
                          font.family: root.contentFontFamily
                          font.pixelSize: root.uiFont.caption
                          font.bold: parent.isCurrent
                          color: parent.isCurrent ? Commons.Color.accent : root.contentForeground
                        }

                        MouseArea {
                          anchors.fill: parent
                          cursorShape: Qt.PointingHandCursor
                          onClicked: if (root.store) root.store.updateAiPreferences(root.aiProvider, modelData.id, root.aiModel)
                        }
                      }
                    }
                  }
                }
              }

              RowDivider {}

              // Optional Model Override row
              Item {
                width: parent.width
                height: root.rowHeight

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(14)
                  anchors.rightMargin: Style.space(14)
                  spacing: Style.space(8)

                  Text {
                    Layout.fillWidth: true
                    text: "Model (optional)"
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: root.contentFontFamily
                    font.pixelSize: root.uiFont.body
                    color: root.contentForeground
                  }

                  Rectangle {
                    Layout.preferredWidth: Style.space(150)
                    Layout.preferredHeight: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
                    radius: Style.space(4)
                    color: aiModelInput.activeFocus
                      ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
                      : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.04)
                    border.color: aiModelInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)
                    border.width: 1

                    SafeTextInput {
                      id: aiModelInput
                      maximumLength: 120
                      anchors.fill: parent
                      anchors.leftMargin: Style.space(6)
                      anchors.rightMargin: Style.space(6)
                      verticalAlignment: Text.AlignVCenter
                      text: root.aiModel
                      font.family: root.contentFontFamily
                      font.pixelSize: root.uiFont.caption
                      color: root.contentForeground
                      selectByMouse: true
                      onEditingFinished: {
                        var cleaned = Model.aiModel(text)
                        text = cleaned
                        if (cleaned !== root.aiModel && root.store) {
                          root.store.updateAiPreferences(root.aiProvider, root.aiLanguage, cleaned)
                        }
                      }
                      onAccepted: editingFinished()

                      Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: "CLI default"
                        textFormat: Text.PlainText
                        font.family: root.contentFontFamily
                        font.pixelSize: root.uiFont.caption
                        color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.35)
                        visible: !aiModelInput.text && !aiModelInput.activeFocus
                      }
                    }
                  }
                }
              }
            }
          }
        }

        // 4. Group: READING OPTIONS
        Column {
          width: parent.width
          spacing: Style.space(6)

          Text {
            text: "READING"
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            font.bold: true
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
          }

          Rectangle {
            width: parent.width
            height: readingCardCol.implicitHeight
            radius: Style.space(6)
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.03)
            border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
            border.width: 1

            Column {
              id: readingCardCol
              width: parent.width

              SegmentedSettingRow {
                label: "Refresh interval"
                choices: [5, 15, 30, 60]
                currentValue: root.pollIntervalMinutes
                unitSuffix: "m"
                onSelected: function(v) { root.saveSetting({ pollIntervalMinutes: v }) }
              }

              RowDivider {}

              SegmentedSettingRow {
                label: "Articles per feed"
                choices: [10, 20, 30, 50]
                currentValue: root.maxItemsPerFeed
                onSelected: function(v) { root.saveSetting({ maxItemsPerFeed: v }) }
              }

              RowDivider {}

              SegmentedSettingRow {
                label: "Items per page"
                choices: [10, 20, 50]
                currentValue: root.itemsPerPage
                onSelected: function(v) { root.saveSetting({ itemsPerPage: v }) }
              }

              RowDivider {}

              // Feed retention time
              Item {
                width: parent.width
                height: root.rowHeight

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(14)
                  anchors.rightMargin: Style.space(14)
                  spacing: Style.space(8)

                  Text {
                    Layout.fillWidth: true
                    text: "Feed retention time"
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: root.contentFontFamily
                    font.pixelSize: root.uiFont.body
                    color: root.contentForeground
                  }

                  Row {
                    spacing: Style.space(6)

                    Rectangle {
                      width: Style.space(48)
                      height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
                      radius: Style.space(4)
                      color: retentionInput.activeFocus
                        ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
                        : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.04)
                      border.color: retentionInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)
                      border.width: 1

                      SafeTextInput {
                        id: retentionInput
                        maximumLength: 4
                        digitsOnly: true
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: String(root.retentionDays)
                        font.family: root.contentFontFamily
                        font.pixelSize: root.uiFont.caption
                        font.bold: true
                        color: root.contentForeground
                        selectByMouse: true
                        inputMethodHints: Qt.ImhDigitsOnly
                        onEditingFinished: {
                          var val = Model.normalizeRetentionDays(text, root.retentionDays)
                          text = String(val)
                          if (val !== root.retentionDays) {
                            root.saveSetting({ retentionDays: val })
                          }
                        }
                      }
                    }

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      text: "days"
                      textFormat: Text.PlainText
                      font.family: root.contentFontFamily
                      font.pixelSize: root.uiFont.caption
                      color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.6)
                    }
                  }
                }
              }

              RowDivider {}

              // Unread-only default
              Item {
                width: parent.width
                height: root.rowHeight

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(14)
                  anchors.rightMargin: Style.space(14)
                  spacing: Style.space(8)

                  Text {
                    Layout.fillWidth: true
                    text: "Unread-only default"
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: root.contentFontFamily
                    font.pixelSize: root.uiFont.body
                    color: root.contentForeground
                  }

                  Rectangle {
                    width: Style.space(36)
                    height: Style.space(20)
                    radius: Style.space(10)
                    color: root.unreadOnlyDefault
                      ? Commons.Color.accent
                      : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.15)

                    Rectangle {
                      width: Style.space(16)
                      height: Style.space(16)
                      radius: width / 2
                      anchors.verticalCenter: parent.verticalCenter
                      x: root.unreadOnlyDefault ? parent.width - width - Style.space(2) : Style.space(2)
                      color: Commons.Color.background
                      Behavior on x { NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }
                    }

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.saveSetting({ unreadOnlyDefault: !root.unreadOnlyDefault })
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
