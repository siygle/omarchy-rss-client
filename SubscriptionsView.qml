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

  property string filterQuery: ""
  property bool showAddComposer: false
  property string draftUrl: ""
  property string draftTitle: ""
  property string draftCategory: ""
  property string editingUrl: ""
  readonly property bool isEditing: Boolean(root.editingUrl)
  property string selectedCategory: ""
  property bool isCustomCategoryMode: false
  property bool categoryDropdownOpen: false
  property string customCategoryText: ""
  property real dropdownX: 0
  property real dropdownY: 0
  readonly property int inputRowHeight: Math.max(Style.space(28), root.uiFont.body + Style.space(16))
  readonly property int addComposerHeight: root.inputRowHeight * 2 + Style.space(24)

  property string statusMessage: ""
  property bool statusIsError: false

  onVisibleChanged: {
    if (!root.visible) {
      root.statusMessage = ""
      root.statusIsError = false
      root.showAddComposer = false
      root.resetComposer()
    }
  }

  onCategoryDropdownOpenChanged: {
    if (root.categoryDropdownOpen) {
      var pt = categorySelector.mapToItem(root, 0, categorySelector.height + Style.space(4))
      root.dropdownX = pt.x
      root.dropdownY = pt.y
    }
  }

  signal backRequested()

  readonly property var filteredSubs: {
    var list = root.subscriptions || []
    var q = root.filterQuery.trim().toLowerCase()
    if (!q) return list
    var out = []
    for (var i = 0; i < list.length; i++) {
      var s = list[i]
      var hay = [s.title, s.url, s.category].join(" ").toLowerCase()
      if (hay.indexOf(q) !== -1) out.push(s)
    }
    return out
  }

  function handleEscape() {
    if (root.categoryDropdownOpen) {
      root.categoryDropdownOpen = false
      return true
    }
    if (root.showAddComposer) {
      root.resetComposer()
      root.showAddComposer = false
      return true
    }
    return false
  }

  function resetComposer() {
    root.draftUrl = ""
    root.draftTitle = ""
    root.draftCategory = ""
    root.editingUrl = ""
    root.selectedCategory = ""
    root.isCustomCategoryMode = false
    root.categoryDropdownOpen = false
    root.customCategoryText = ""
  }

  function startAddFeed() {
    root.resetComposer()
    root.showAddComposer = true
    root.statusMessage = ""
  }

  function startEditFeed(sub) {
    if (!sub) return
    root.draftUrl = sub.url || ""
    root.draftTitle = sub.title || ""
    root.draftCategory = sub.category || ""
    root.editingUrl = sub.url || ""
    root.selectedCategory = sub.category || ""
    root.isCustomCategoryMode = false
    root.categoryDropdownOpen = false
    root.customCategoryText = ""
    root.showAddComposer = true
    root.statusMessage = ""
  }

  function saveFeed() {
    var catToSave = root.isCustomCategoryMode ? root.customCategoryText : (root.selectedCategory || root.draftCategory)
    var res = root.isEditing
      ? Model.updateSubscription(root.subscriptions, root.editingUrl, root.draftUrl, root.draftTitle, catToSave)
      : Model.addSubscription(root.subscriptions, root.draftUrl, root.draftTitle, catToSave)
    if (!res.ok) {
      console.log("[RSS-CLIENT] saveFeed failed:", res.error)
      root.statusMessage = res.error
      root.statusIsError = true
      return
    }

    var saved = root.isEditing ? res.updatedSub : res.newSub
    root.statusMessage = (root.isEditing ? "Updated " : "Added ") + (saved.title || saved.url)
    root.statusIsError = false
    root.resetComposer()
    root.showAddComposer = false

    if (root.store) root.store.updateSubscriptions(res.subscriptions)
  }

  function removeSub(sub) {
    var res = Model.removeSubscription(root.subscriptions, sub.url)
    if (res.ok) {
      root.statusMessage = "Removed " + (sub.title || sub.url)
      root.statusIsError = false
      if (root.store) root.store.updateSubscriptions(res.subscriptions)
    }
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: Style.space(8)

    // 1. Header Bar
    RowLayout {
      Layout.fillWidth: true
      Layout.preferredHeight: Style.space(32)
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
        text: "Subscriptions"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.subtitle
        font.bold: true
        color: root.contentForeground
      }

      Text {
        Layout.fillWidth: true
        text: "(" + (root.subscriptions || []).length + ")"
        textFormat: Text.PlainText
        font.family: root.contentFontFamily
        font.pixelSize: root.uiFont.caption
        color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.45)
      }

      Rectangle {
        id: addBtn
        Layout.preferredHeight: Math.max(Style.space(26), root.uiFont.caption + Style.space(14))
        Layout.preferredWidth: addText.implicitWidth + Style.space(28)
        radius: Style.space(4)
        color: root.showAddComposer
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.2)
          : (addHover.containsMouse ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08) : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.04))
        border.color: root.showAddComposer ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
        border.width: 1

        Row {
          anchors.centerIn: parent
          spacing: Style.space(4)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.showAddComposer ? "󰅖" : "󰐕"
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            color: root.showAddComposer ? Commons.Color.accent : root.contentForeground
          }

          Text {
            id: addText
            anchors.verticalCenter: parent.verticalCenter
            text: root.showAddComposer ? "Cancel" : "Add feed"
            textFormat: Text.PlainText
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.caption
            font.bold: true
            color: root.showAddComposer ? Commons.Color.accent : root.contentForeground
          }
        }

        MouseArea {
          id: addHover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (root.showAddComposer) {
              root.resetComposer()
              root.showAddComposer = false
            } else {
              root.startAddFeed()
            }
          }
        }
      }
    }

    // Status / Feedback Banner
    Rectangle {
      visible: Boolean(root.statusMessage)
      Layout.fillWidth: true
      Layout.preferredHeight: Style.space(24)
      radius: Style.space(4)
      color: root.statusIsError
        ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.14)
        : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12)
      border.color: root.statusIsError
        ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.35)
        : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
      border.width: 1

      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(6)

        Text {
          text: root.statusIsError ? "󰅚" : "󰄬"
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.caption
          color: root.statusIsError ? Commons.Color.urgent : Commons.Color.accent
        }

        Text {
          Layout.fillWidth: true
          text: root.statusMessage
          elide: Text.ElideRight
          textFormat: Text.PlainText
          font.family: root.contentFontFamily
          font.pixelSize: root.uiFont.caption
          font.bold: true
          color: root.statusIsError ? Commons.Color.urgent : Commons.Color.accent
        }
      }
    }

    // 2. Add/Edit Composer
    Rectangle {
      visible: root.showAddComposer
      Layout.fillWidth: true
      Layout.preferredHeight: root.addComposerHeight
      radius: Style.space(6)
      color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.03)
      border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.3)
      border.width: 1
      z: 50

      ColumnLayout {
        anchors.fill: parent
        anchors.margins: Style.space(8)
        spacing: Style.space(6)

        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: root.inputRowHeight
          radius: Style.space(4)
          color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
          border.color: urlInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
          border.width: 1

          SafeTextInput {
            id: urlInput
            maximumLength: 2048
            anchors.fill: parent
            anchors.margins: Style.space(4)
            text: root.draftUrl
            font.family: root.contentFontFamily
            font.pixelSize: root.uiFont.body
            color: root.contentForeground
            onTextChanged: {
              root.draftUrl = text
              if (root.statusIsError) root.statusMessage = ""
            }
            onAccepted: root.saveFeed()
            selectByMouse: true

            Text {
              anchors.fill: parent
              text: "Feed URL (https://...)"
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.body
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.3)
              visible: !urlInput.text && !urlInput.activeFocus
            }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(6)

          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.inputRowHeight
            radius: Style.space(4)
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
            border.color: titleInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
            border.width: 1

            SafeTextInput {
              id: titleInput
              maximumLength: 256
              anchors.fill: parent
              anchors.margins: Style.space(4)
              text: root.draftTitle
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.body
              color: root.contentForeground
              onTextChanged: root.draftTitle = text
              onAccepted: root.saveFeed()
              selectByMouse: true

              Text {
                anchors.fill: parent
                text: "Title (optional)"
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.body
                color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.3)
                visible: !titleInput.text && !titleInput.activeFocus
              }
            }
          }

          Item {
            id: categorySelector
            Layout.fillWidth: true
            Layout.preferredHeight: root.inputRowHeight
            z: 30

            Rectangle {
              visible: root.isCustomCategoryMode
              anchors.fill: parent
              radius: Style.space(4)
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
              border.color: customCatInput.activeFocus ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
              border.width: 1

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(6)
                anchors.rightMargin: Style.space(4)
                spacing: Style.space(2)

                SafeTextInput {
                  id: customCatInput
                  Layout.fillWidth: true
                  Layout.fillHeight: true
                  maximumLength: 128
                  verticalAlignment: Text.AlignVCenter
                  text: root.customCategoryText
                  font.family: root.contentFontFamily
                  font.pixelSize: root.uiFont.caption
                  color: root.contentForeground
                  onTextChanged: root.customCategoryText = text
                  onAccepted: root.saveFeed()
                  selectByMouse: true

                  Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: "New category..."
                    textFormat: Text.PlainText
                    font.family: root.contentFontFamily
                    font.pixelSize: root.uiFont.caption
                    color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.35)
                    visible: !customCatInput.text && !customCatInput.activeFocus
                  }
                }

                IconButton {
                  width: Style.space(18)
                  height: Style.space(18)
                  radius: Style.space(3)
                  icon: "󰅖"
                  iconSize: root.uiFont.caption
                  fontFamily: root.contentFontFamily
                  foreground: root.contentForeground
                  iconColor: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.6)
                  hoverColor: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.15)
                  onClicked: {
                    root.isCustomCategoryMode = false
                    root.customCategoryText = ""
                  }
                }
              }
            }

            Rectangle {
              visible: !root.isCustomCategoryMode
              anchors.fill: parent
              radius: Style.space(4)
              color: catBtnHover.containsMouse
                ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
                : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
              border.color: root.categoryDropdownOpen ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
              border.width: 1

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(6)
                anchors.rightMargin: Style.space(6)
                spacing: Style.space(4)

                Text {
                  Layout.fillWidth: true
                  text: root.selectedCategory ? root.selectedCategory : "Category: None"
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  font.family: root.contentFontFamily
                  font.pixelSize: root.uiFont.caption
                  font.bold: Boolean(root.selectedCategory)
                  color: root.selectedCategory ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.65)
                }

                Text {
                  text: root.categoryDropdownOpen ? "󰅃" : "󰅀"
                  textFormat: Text.PlainText
                  font.family: root.contentFontFamily
                  font.pixelSize: root.uiFont.caption
                  color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.5)
                }
              }

              MouseArea {
                id: catBtnHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.categoryDropdownOpen = !root.categoryDropdownOpen
              }
            }
          }

          Rectangle {
            Layout.preferredWidth: Style.space(80)
            Layout.preferredHeight: root.inputRowHeight
            radius: Style.space(4)
            readonly property bool canSave: Boolean(String(root.draftUrl || "").trim())
            color: canSave ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
            opacity: canSave ? 1.0 : 0.4

            Text {
              anchors.centerIn: parent
              text: root.isEditing ? "Update" : "Save"
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.body
              font.bold: true
              color: Commons.Color.background
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: parent.canSave ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: root.saveFeed()
            }
          }
        }
      }
    }

    // 3. Search Bar
    SearchField {
      Layout.fillWidth: true
      placeholderText: "Search subscriptions..."
      contentForeground: root.contentForeground
      contentFontFamily: root.contentFontFamily
      uiFont: root.uiFont
      onTextChanged: root.filterQuery = text
      onCleared: root.filterQuery = ""
    }

    // 4. Subscriptions List
    ListView {
      id: subListView
      Layout.fillWidth: true
      Layout.fillHeight: true
      model: root.filteredSubs
      spacing: Style.space(4)
      clip: true

      delegate: Rectangle {
        id: subRow
        width: subListView.width
        height: Math.max(Style.space(46), root.uiFont.body + root.uiFont.caption + Style.space(22))
        radius: Style.space(4)
        color: rowHover.containsMouse
          ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.05)
          : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.02)
        border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.06)
        border.width: 1

        MouseArea {
          id: rowHover
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.NoButton
        }

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: Style.space(8)
          anchors.rightMargin: Style.space(8)
          spacing: Style.space(8)

          Column {
            Layout.fillWidth: true
            spacing: 1

            Text {
              width: parent.width
              text: modelData.title || modelData.url
              elide: Text.ElideRight
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.body
              font.bold: true
              color: modelData.enabled !== false ? root.contentForeground : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
            }

            Text {
              width: parent.width
              text: modelData.url
              elide: Text.ElideRight
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.4)
            }
          }

          Rectangle {
            id: catBadge
            visible: Boolean(modelData.category)
            Layout.preferredHeight: Math.max(Style.space(20), catBadgeText.implicitHeight + Style.space(6))
            Layout.preferredWidth: catBadgeText.implicitWidth + Style.space(10)
            radius: Layout.preferredHeight / 2
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12)
            border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.25)
            border.width: 1

            Text {
              id: catBadgeText
              anchors.centerIn: parent
              text: modelData.category || ""
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              font.bold: true
              color: Commons.Color.accent
            }
          }

          IconButton {
            width: Style.space(26)
            height: Style.space(26)
            icon: "󰏫"
            iconSize: root.uiFont.body
            fontFamily: root.contentFontFamily
            foreground: root.contentForeground
            iconColor: hovered ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.45)
            hoverColor: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.15)
            tip: "Edit feed"
            onClicked: root.startEditFeed(modelData)
          }

          IconButton {
            width: Style.space(26)
            height: Style.space(26)
            icon: "󰆴"
            iconSize: root.uiFont.body
            fontFamily: root.contentFontFamily
            foreground: root.contentForeground
            iconColor: hovered ? Commons.Color.urgent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.35)
            hoverColor: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.15)
            tip: "Remove feed"
            onClicked: root.removeSub(modelData)
          }
        }
      }
    }
  }

  // Root-level dropdown overlay so clicks outside close the menu cleanly.
  Item {
    id: dropdownOverlay
    anchors.fill: parent
    visible: root.categoryDropdownOpen && !root.isCustomCategoryMode
    z: 1000

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      onClicked: root.categoryDropdownOpen = false
    }

    Rectangle {
      x: Math.max(0, Math.min(root.width - width, root.dropdownX))
      y: Math.max(0, Math.min(root.height - height, root.dropdownY))
      width: Math.max(Style.space(120), categorySelector.width)
      height: Math.min(Style.space(200), overlayCatMenuColumn.implicitHeight + Style.space(8))
      radius: Style.space(4)
      color: Commons.Color.background
      border.color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.2)
      border.width: 1
      clip: true

      Flickable {
        anchors.fill: parent
        anchors.margins: Style.space(4)
        contentHeight: overlayCatMenuColumn.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: overlayCatMenuColumn
          width: parent.width
          spacing: Style.space(2)

          Rectangle {
            width: parent.width
            height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
            radius: Style.space(3)
            color: overlayNoCatHover.containsMouse
              ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
              : (!root.selectedCategory ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12) : "transparent")

            Text {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              text: "No category"
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              font.bold: !root.selectedCategory
              color: !root.selectedCategory ? Commons.Color.accent : Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.7)
            }

            MouseArea {
              id: overlayNoCatHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.selectedCategory = ""
                root.categoryDropdownOpen = false
              }
            }
          }

          Repeater {
            model: Model.getAvailableCategories(root.subscriptions)
            delegate: Rectangle {
              width: overlayCatMenuColumn.width
              height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
              radius: Style.space(3)
              readonly property bool isSelected: root.selectedCategory === modelData.display || root.selectedCategory === modelData.name
              color: overlayCatItemHover.containsMouse
                ? Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.08)
                : (isSelected ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12) : "transparent")

              Text {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(6)
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.display
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: root.contentFontFamily
                font.pixelSize: root.uiFont.caption
                font.bold: isSelected
                color: isSelected ? Commons.Color.accent : root.contentForeground
              }

              MouseArea {
                id: overlayCatItemHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.selectedCategory = modelData.display
                  root.categoryDropdownOpen = false
                }
              }
            }
          }

          Rectangle {
            width: parent.width
            height: 1
            color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.1)
          }

          Rectangle {
            width: parent.width
            height: Math.max(Style.space(24), root.uiFont.caption + Style.space(12))
            radius: Style.space(3)
            color: overlayNewCatBtnHover.containsMouse
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.15)
              : "transparent"

            Text {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              text: "+ Create new category"
              textFormat: Text.PlainText
              font.family: root.contentFontFamily
              font.pixelSize: root.uiFont.caption
              font.bold: true
              color: Commons.Color.accent
            }

            MouseArea {
              id: overlayNewCatBtnHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.categoryDropdownOpen = false
                root.isCustomCategoryMode = true
                root.customCategoryText = ""
                customCatInput.forceActiveFocus()
              }
            }
          }
        }
      }
    }
  }
}
