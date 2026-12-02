import QtQuick
import Quickshell
import Quickshell.Io
import "lib/model.mjs" as Model

Item {
  id: root
  visible: false

  property string provider: "claude"
  property string language: "auto"
  property string modelName: ""
  property var articleContentMap: ({})

  property bool isGenerating: false
  property string summaryText: ""
  property string summaryError: ""
  property var summaryMeta: null
  property var summaryArticles: []
  property bool _cancelled: false

  signal summarySucceeded(var summarizedArticles)

  readonly property string scriptPath: Model.filePathFromUrl(String(Qt.resolvedUrl("scripts/ai_summarize.py")))
  readonly property string promptPath: (Quickshell.env("HOME") || "") + "/.local/share/omarchy-rss-client/summary_prompt.txt"

  function clearSummary() {
    root.summaryText = ""
    root.summaryError = ""
    root.summaryMeta = null
    root.summaryArticles = []
  }

  function cancel() {
    if (!summaryProcess.running) return
    root._cancelled = true
    summaryProcess.running = false
    root.isGenerating = false
    root.summaryError = "Summary cancelled"
  }

  function summarize(articles, scopeLabel, totalMatched) {
    var list = articles || []
    if (list.length === 0) {
      root.summaryError = "No articles match the selected target"
      return
    }
    if (summaryProcess.running) {
      root._cancelled = true
      summaryProcess.running = false
    }

    var activeProvider = Model.aiProvider(root.provider)
    var activeLanguage = Model.aiLanguage(root.language)
    var activeModel = Model.aiModel(root.modelName)
    var prompt = Model.buildSummaryPrompt(list, {
      language: activeLanguage,
      scopeLabel: scopeLabel,
      articleContentMap: root.articleContentMap
    })

    promptFile.setText(prompt)

    root._cancelled = false
    root.isGenerating = true
    root.summaryError = ""
    root.summaryArticles = list.slice()
    root.summaryMeta = {
      count: list.length,
      totalMatched: totalMatched || list.length,
      scopeLabel: scopeLabel || "Selected articles",
      provider: activeProvider,
      language: activeLanguage,
      generatedAtMs: Date.now()
    }

    var cmd = [
      "python3",
      root.scriptPath,
      "--provider", activeProvider,
      "--prompt-file", root.promptPath
    ]
    if (activeModel) {
      cmd.push("--model", activeModel)
    }

    summaryProcess.command = cmd
    Qt.callLater(function() {
      if (!root._cancelled) summaryProcess.running = true
    })
  }

  FileView {
    id: promptFile
    path: root.promptPath
    watchChanges: false
    atomicWrites: true
    printErrors: false
  }

  Process {
    id: summaryProcess
    stdout: StdioCollector { id: summaryStdout; waitForEnd: true }
    stderr: StdioCollector { id: summaryStderr; waitForEnd: true }
    onExited: function(exitCode) {
      if (root._cancelled) {
        root._cancelled = false
        root.isGenerating = false
        return
      }
      root.isGenerating = false
      if (exitCode === 0) {
        var text = String(summaryStdout.text || "").trim()
        if (text) {
          root.summaryText = text
          root.summaryError = ""
          root.summarySucceeded(root.summaryArticles)
        } else {
          root.summaryError = "AI returned an empty summary"
        }
      } else {
        var err = String(summaryStderr.text || "").trim()
        root.summaryError = err || ("Summary failed (exit " + exitCode + ")")
      }
    }
  }
}
