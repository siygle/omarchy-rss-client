#!/usr/bin/env python3
"""Run a local AI CLI (claude or opencode) to summarize RSS articles safely."""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

# The digest embeds untrusted publisher text, so summarization only runs on CLIs
# that can be made genuinely tool-free (no file-reading, shell, network, or MCP
# tools in the model's tool list). codex is intentionally excluded: `codex exec`
# always exposes its shell tool and has no flag to remove it, so even a
# read-only sandbox still presents a local-reading tool to the untrusted text.
ALLOWED_PROVIDERS = ("claude", "opencode")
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
#   opencode  a deny-all opencode.json ({"permission": {"*": "deny"}}) written
#           into the sandbox cwd, run in an isolated config environment (see
#           opencode_env) on a private --standalone server, so no inherited
#           global, agent, or env-injected rule can re-allow a tool after the
#           deny. A tool whose catch-all rule is "deny" is removed from the
#           model's tool list entirely, so read, grep, glob, bash, edit,
#           webfetch and the rest are all gone, not merely gated. --auto is
#           never passed, so nothing is auto-approved either.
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

    if provider == "opencode":
        cmd = [
            "opencode",
            "run",
            "--standalone",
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
# written into the sandbox working directory (its cwd) before it runs. The
# catch-all "*": "deny" removes every tool (read, grep, glob, list, bash, edit,
# task, webfetch, websearch, ...) from the model's tool list, leaving a pure
# text-generation session for the untrusted digest. --auto is never passed.
def opencode_sandbox_config() -> dict:
    return {
        "$schema": "https://opencode.ai/config.json",
        "permission": {"*": "deny"},
    }


def write_provider_sandbox(provider: str, workdir: str) -> None:
    if provider != "opencode":
        return
    with open(os.path.join(workdir, "opencode.json"), "w", encoding="utf-8") as f:
        json.dump(opencode_sandbox_config(), f)
    os.makedirs(os.path.join(workdir, "xdg-config"), exist_ok=True)


# opencode merges every config source in order and evaluates permission rules
# last-match-wins, with agent rules appended after top-level ones. A global
# ~/.config/opencode config (for example `agents.build.permissions` allowing
# "*"), or a config injected through OPENCODE_CONFIG, OPENCODE_CONFIG_CONTENT,
# or OPENCODE_CONFIG_DIR, would therefore land after the sandbox's deny and
# re-enable tools. The summary process gets an empty XDG_CONFIG_HOME and none
# of those variables, so the sandbox opencode.json is the only user-level
# config it loads. Credentials live in the data dir (XDG_DATA_HOME), which is
# left alone. --standalone (in build_command) runs a private server that sees
# this environment instead of the shared background service, which was started
# with the user's own config.
def opencode_env(base: dict, workdir: str) -> dict:
    env = {
        k: v for k, v in base.items()
        if not k.startswith("OPENCODE_CONFIG") and k != "OPENCODE_PERMISSION"
    }
    env["XDG_CONFIG_HOME"] = os.path.join(workdir, "xdg-config")
    return env


def provider_env(provider: str, workdir: str) -> dict:
    if provider == "opencode":
        return opencode_env(dict(os.environ), workdir)
    return dict(os.environ)


# The sandbox lives under the per-user runtime dir when there is one, so the
# directories opencode searches above its cwd for project configs are not the
# world-writable /tmp.
def sandbox_parent() -> str | None:
    runtime = os.environ.get("XDG_RUNTIME_DIR", "")
    if runtime and os.path.isdir(runtime) and os.stat(runtime).st_uid == os.getuid():
        return runtime
    return None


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
            # Only the config-related variables, so no secret from the caller's
            # environment is echoed.
            "env": {
                k: v for k, v in provider_env(provider, "<workdir>").items()
                if k.startswith("OPENCODE_") or k == "XDG_CONFIG_HOME"
            },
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

    with tempfile.TemporaryDirectory(prefix="omarchy-rss-ai-", dir=sandbox_parent()) as workdir:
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
                env=provider_env(provider, workdir),
                timeout=timeout_sec,
            )
        except subprocess.TimeoutExpired:
            sys.stderr.write(f"Summary timed out after {timeout_sec}s with {provider}\n")
            return 124
        except OSError as exc:
            sys.stderr.write(f"Failed to launch {provider}: {exc}\n")
            return 4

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
