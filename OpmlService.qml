import QtQuick
import Quickshell.Io
import "lib/model.mjs" as Model

Item {
  id: root
  visible: false

  property var subscriptions: []
  property var lastImportResult: null
  property string lastImportMessage: ""
  property string selectedOpmlPath: ""
  property string selectedExportPath: ""

  readonly property string readScriptPath: Model.filePathFromUrl(String(Qt.resolvedUrl("scripts/read_opml.py")))
  readonly property string saveDialogScriptPath: Model.filePathFromUrl(String(Qt.resolvedUrl("scripts/opml_save_dialog.py")))

  signal importSucceeded(var newSubscriptions, var newFeeds)

  function clearStatus() {
    root.lastImportMessage = ""
    root.lastImportResult = null
  }

  function requestImport() {
    if (opmlSelectProcess.running || opmlValidateAndReadProcess.running) return
    root.selectedOpmlPath = ""
    opmlSelectProcess.running = true
  }

  function handleSelectedImportFile(fileUrlOrPath) {
    var raw = String(fileUrlOrPath || "").trim()
    if (!raw) return
    var resolvedPath = Model.filePathFromUrl(raw)
    if (!resolvedPath) return
    root.selectedOpmlPath = resolvedPath
    opmlValidateAndReadProcess.sourcePath = resolvedPath
    opmlValidateAndReadProcess.command = ["python3", root.readScriptPath, resolvedPath]
    opmlValidateAndReadProcess.running = true
  }

  function defaultExportFilename() {
    var now = new Date()
    var year = now.getFullYear()
    var m = now.getMonth() + 1
    var d = now.getDate()
    var monthStr = m < 10 ? ("0" + m) : String(m)
    var dayStr = d < 10 ? ("0" + d) : String(d)
    return "omarchy-rss-client-" + year + "-" + monthStr + "-" + dayStr + ".opml"
  }

  function requestExport() {
    if (opmlExportSelectProcess.running) return
    root.selectedExportPath = ""
    var defaultName = defaultExportFilename()
    console.log("[RSS-CLIENT] requestOpmlFileExport entered, defaultName:", defaultName)
    opmlExportSelectProcess.command = [
      "python3",
      root.saveDialogScriptPath,
      "--title", "Export OPML file",
      "--default-name", defaultName,
      "--extensions", "opml xml"
    ]
    opmlExportSelectProcess.running = true
  }

  function handleSelectedExportFile(fileUrlOrPath) {
    var raw = String(fileUrlOrPath || "").trim()
    if (!raw) return
    var resolvedPath = Model.filePathFromUrl(raw)
    if (!resolvedPath) return
    if (!/\.opml$/i.test(resolvedPath) && !/\.xml$/i.test(resolvedPath)) {
      resolvedPath += ".opml"
    }
    console.log("[RSS-CLIENT] handleSelectedExportFile target:", Model.redactForLog(Model.filenameFromPath(resolvedPath)))
    var opmlContent = Model.generateOpml(root.subscriptions)
    opmlExportFile.path = resolvedPath
    opmlExportFile.setText(opmlContent + "\n")
    var filename = Model.filenameFromPath(resolvedPath)
    var msg = "Saved " + filename + " (" + (root.subscriptions || []).length + " feeds)"
    root.lastImportMessage = msg
    root.lastImportResult = { status: "success", message: msg, exported: (root.subscriptions || []).length }
  }

  Process {
    id: opmlSelectProcess
    command: ["omarchy-file-select", "--title", "Select OPML file", "--extensions", "opml xml"]
    stdout: StdioCollector {
      id: opmlSelectStdout
      waitForEnd: true
      onStreamFinished: {
        var path = String(opmlSelectStdout.text || "").trim()
        if (path) root.selectedOpmlPath = path
      }
    }
    onExited: function(exitCode) {
      if (exitCode === 0 && root.selectedOpmlPath) {
        root.handleSelectedImportFile(root.selectedOpmlPath)
      }
    }
  }

  Process {
    id: opmlValidateAndReadProcess
    property string sourcePath: ""
    stdout: StdioCollector { id: opmlStdout; waitForEnd: true }
    stderr: StdioCollector { id: opmlStderr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var err = String(opmlStderr.text || "").trim() || "Failed to read file"
        root.lastImportResult = {
          status: "error",
          imported: 0,
          duplicates: 0,
          invalid: 0,
          message: err
        }
        root.lastImportMessage = err
        return
      }
      var content = String(opmlStdout.text || "")
      var filename = Model.filenameFromPath(opmlValidateAndReadProcess.sourcePath)
      var parseDetails = Model.parseImportDetails(content)
      var result = Model.calculateImportResult(root.subscriptions, parseDetails, filename)
      console.log("[omarchy-rss-client] parsed count: " + parseDetails.feeds.length + ", imported: " + result.imported + ", duplicates: " + result.duplicates + ", invalid: " + result.invalid)
      root.lastImportResult = result
      root.lastImportMessage = result.message
      if (result.status === "success" && (result.imported > 0 || result.duplicates > 0)) {
        root.importSucceeded(result.newSubscriptions, result.newFeeds)
        console.log("[omarchy-rss-client] persisted feed count: " + result.newFeeds.length)
      }
    }
  }

  Process {
    id: opmlExportSelectProcess
    stdout: StdioCollector {
      id: opmlExportSelectStdout
      waitForEnd: true
      onStreamFinished: {
        var path = String(opmlExportSelectStdout.text || "").trim()
        if (path) root.selectedExportPath = path
      }
    }
    onExited: function(exitCode) {
      console.log("[RSS-CLIENT] opmlExportSelectProcess exited with code:", exitCode, "file:", Model.redactForLog(Model.filenameFromPath(root.selectedExportPath)))
      if (exitCode === 0 && root.selectedExportPath) {
        root.handleSelectedExportFile(root.selectedExportPath)
      }
    }
  }

  FileView {
    id: opmlExportFile
    watchChanges: false
    atomicWrites: true
    printErrors: true
  }
}
