#!/usr/bin/env python3
"""Run a local AI CLI (claude, codex, opencode) to summarize RSS articles safely."""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

ALLOWED_PROVIDERS = ("claude", "codex", "opencode")
MAX_PROMPT_BYTES = 512 * 1024
MAX_OUTPUT_CHARS = 60000


def read_prompt(path: str) -> str:
    if not path or not os.path.exists(path):
        raise ValueError("Prompt file not found")
    if not os.path.isfile(path):
        raise ValueError("Prompt path is not a regular file")
    if os.path.getsize(path) > MAX_PROMPT_BYTES:
        raise ValueError("Prompt file exceeds size limit")
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        return f.read()


def validate_model(raw: str) -> str:
    model = (raw or "").strip()
    if not model:
        return ""
    if model.startswith("-") or len(model) > 120 or any(c in model for c in ("\n", "\r", "\0")):
        raise ValueError("Invalid model name")
    return model


# The digest prompt contains untrusted feed text, so the summarization session
# must have no tools that read local files, run commands, or reach the network.
# Each provider is invoked on its strongest tools-disabled path:
#   claude  --restricted (no Bash/code tools, no WebFetch, ignores user/project
#           settings) + --strict-mcp-config (no MCP servers) + --tools "" (names
#           no tool, so WebFetch stays off too).
#   codex   exec --sandbox read-only (model-run commands cannot write or reach
#           the network, so feed text cannot drive a write or an exfiltration)
#           + --ignore-user-config (do not load $CODEX_HOME/config.toml, so no
#           user-configured MCP servers are inherited) + --ignore-rules (skip
#           user/project execpolicy). codex exec has no flag that removes its
#           shell tool, so it is confined rather than removed: read-only, no
#           network, no MCP, run in an empty temp directory. claude and
#           opencode below are the fully tool-free paths.
#   opencode  a deny-all opencode.json written into the sandbox cwd blocks the
#           edit, bash, and webfetch tools, and --auto is never passed, so no
#           gated tool is auto-approved in this non-interactive run.
def build_command(provider: str, model: str, out_path: str, prompt_copy_path: str) -> tuple[list[str], bool]:
    """Return (argv, use_stdin)."""
    if provider == "claude":
        cmd = [
            "claude",
            "-p",
            "--restricted",
            "--strict-mcp-config",
            "--tools",
            "",
            "--no-session-persistence",
            "--output-format",
            "text",
        ]
        if model:
            cmd.extend(["--model", model])
        return cmd, True

    if provider == "codex":
        cmd = [
            "codex",
            "exec",
            "--sandbox",
            "read-only",
            "--ignore-user-config",
            "--ignore-rules",
            "--skip-git-repo-check",
            "--ephemeral",
            "-o",
            out_path,
        ]
        if model:
            cmd.extend(["-m", model])
        cmd.append("-")
        return cmd, True

    if provider == "opencode":
        cmd = [
            "opencode",
            "run",
            "--archived",
            "--file",
            prompt_copy_path,
        ]
        if model:
            cmd.extend(["--model", model])
        cmd.append("Follow the summarization instructions in the attached file and reply with plain text only.")
        return cmd, False

    raise ValueError(f"Unsupported provider: {provider}")


# opencode has no flag to disable its tools, so a deny-all project config is
# written into the sandbox working directory (its cwd) before it runs. It
# denies the mutating and network tools and auto-approves nothing.
def opencode_sandbox_config() -> dict:
    return {
        "$schema": "https://opencode.ai/config.json",
        "permission": {"edit": "deny", "bash": "deny", "webfetch": "deny"},
    }


def write_provider_sandbox(provider: str, workdir: str) -> None:
    if provider != "opencode":
        return
    with open(os.path.join(workdir, "opencode.json"), "w", encoding="utf-8") as f:
        json.dump(opencode_sandbox_config(), f)


def main() -> int:
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--provider", default="claude")
    parser.add_argument("--prompt-file", default="")
    parser.add_argument("--model", default="")
    parser.add_argument("--timeout", type=int, default=180)
    parser.add_argument("--check-providers", action="store_true")
    parser.add_argument("--print-command", action="store_true")
    args, _ = parser.parse_known_args()

    if args.check_providers:
        available = [p for p in ALLOWED_PROVIDERS if shutil.which(p)]
        sys.stdout.write(json.dumps({"available": available}) + "\n")
        return 0

    provider = (args.provider or "").strip().lower()
    if provider not in ALLOWED_PROVIDERS:
        sys.stderr.write(f"Unsupported AI provider: {provider}\n")
        return 2

    # Report the exact hardened invocation without running any CLI, so the
    # tools-disabled summarization path can be asserted in tests.
    if args.print_command:
        try:
            model = validate_model(args.model)
        except ValueError as exc:
            sys.stderr.write(f"{exc}\n")
            return 2
        argv, use_stdin = build_command(provider, model, "<workdir>/last_message.txt", "<workdir>/articles_prompt.txt")
        sys.stdout.write(json.dumps({
            "provider": provider,
            "argv": argv,
            "useStdin": use_stdin,
            "autoApprove": "--auto" in argv or "--dangerously-skip-permissions" in argv
                or "--yolo" in argv or "--dangerously-bypass-approvals-and-sandbox" in argv,
            "sandbox": opencode_sandbox_config() if provider == "opencode" else None,
        }) + "\n")
        return 0

    if not shutil.which(provider):
        sys.stderr.write(f"CLI '{provider}' was not found in PATH. Install it or switch provider in Settings.\n")
        return 3

    try:
        prompt_text = read_prompt(args.prompt_file)
        model = validate_model(args.model)
    except ValueError as exc:
        sys.stderr.write(f"{exc}\n")
        return 2

    if not prompt_text.strip():
        sys.stderr.write("Empty prompt\n")
        return 2

    timeout_sec = max(15, min(600, args.timeout))

    with tempfile.TemporaryDirectory(prefix="omarchy-rss-ai-") as workdir:
        out_path = os.path.join(workdir, "last_message.txt")
        prompt_copy = os.path.join(workdir, "articles_prompt.txt")
        with open(prompt_copy, "w", encoding="utf-8") as f:
            f.write(prompt_text)

        write_provider_sandbox(provider, workdir)
        cmd, use_stdin = build_command(provider, model, out_path, prompt_copy)

        try:
            proc = subprocess.run(
                cmd,
                input=prompt_text if use_stdin else None,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                encoding="utf-8",
                errors="replace",
                cwd=workdir,
                timeout=timeout_sec,
            )
        except subprocess.TimeoutExpired:
            sys.stderr.write(f"Summary timed out after {timeout_sec}s with {provider}\n")
            return 124
        except OSError as exc:
            sys.stderr.write(f"Failed to launch {provider}: {exc}\n")
            return 4

        output = ""
        if provider == "codex" and os.path.isfile(out_path):
            try:
                with open(out_path, "r", encoding="utf-8", errors="replace") as f:
                    output = f.read().strip()
            except OSError:
                output = ""

        if not output:
            output = (proc.stdout or "").strip()

        if proc.returncode != 0 and not output:
            err = (proc.stderr or "").strip() or f"{provider} exited with status {proc.returncode}"
            sys.stderr.write(err[:800] + "\n")
            return proc.returncode or 1

        if not output:
            sys.stderr.write(f"{provider} returned an empty summary\n")
            return 1

        if len(output) > MAX_OUTPUT_CHARS:
            output = output[:MAX_OUTPUT_CHARS].rstrip() + "\n..."

        sys.stdout.write(output + "\n")
        return 0


if __name__ == "__main__":
    sys.exit(main())
