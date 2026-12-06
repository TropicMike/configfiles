#!/usr/bin/env python3
"""Verify which OpenCode configuration documents are loaded, and which model
each agent resolves to in the current working directory.

OpenCode merges config from many sources (global, project, system). Reading the
file you edited tells you nothing about what was actually loaded. This asks the
running service for its effective state instead.

Usage:
    verify_config.py            report on the shared service's location
    verify_config.py --dir .    report on the current directory instead
    verify_config.py --json     raw JSON (config documents + agents)
    verify_config.py --quiet    suppress report; exit 1 if a project config shadows global

`opencode api` binds to the shared background service, whose location is fixed
when that service starts -- it does NOT follow your current directory. For a
directory other than the service's location, pass --dir, which runs a private
standalone server bound to that directory.

Runs on Linux, macOS and Windows. The opencode CLI is located via PATH (npm's
Windows .cmd shim included), falling back to ~/.opencode/bin. XDG_CONFIG_HOME
and XDG_DATA_HOME are honoured when set.
"""

import argparse
from collections import deque
import json
import os
import shutil
import subprocess
import sys


def xdg_dir(env_var, default):
    """Resolve an XDG base directory, using the spec's default if unset."""
    return os.path.expanduser(os.environ.get(env_var) or default)


def norm_path(path):
    """Normalise a path for comparison (case-insensitive on Windows)."""
    return os.path.normcase(os.path.normpath(path)) if path else path


CONFIG_HOME = xdg_dir("XDG_CONFIG_HOME", "~/.config")
DATA_HOME = xdg_dir("XDG_DATA_HOME", "~/.local/share")

GLOBAL_DIR = os.path.join(CONFIG_HOME, "opencode")
GLOBAL_FILES = {norm_path(os.path.join(GLOBAL_DIR, "opencode.json")),
                norm_path(os.path.join(GLOBAL_DIR, "opencode.jsonc"))}
LOG = os.path.join(DATA_HOME, "opencode", "log", "opencode.log")

USE_COLOR = sys.stdout.isatty() and os.environ.get("NO_COLOR") is None


def c(text, code):
    return f"\033[{code}m{text}\033[0m" if USE_COLOR else str(text)


def bold(t):   return c(t, "1")
def dim(t):    return c(t, "2")
def green(t):  return c(t, "32")
def yellow(t): return c(t, "33")
def red(t):    return c(t, "31")
def cyan(t):   return c(t, "36")


def find_opencode():
    """Locate the opencode CLI on PATH, including the Windows shims.

    `opencode` from npm is a .cmd (plus .ps1) wrapper on Windows. CreateProcess
    does not consult PATHEXT, so a bare "opencode" fails there; resolving the
    name with shutil.which() first yields a path that can be executed directly.
    """
    candidates = ["opencode"]
    if os.name == "nt":
        candidates += ["opencode.exe", "opencode.cmd", "opencode.bat",
                       "opencode.ps1"]
    for name in candidates:
        found = shutil.which(name)
        if found:
            return found
    # The installer's private directory is not always on PATH yet.
    exe = "opencode.exe" if os.name == "nt" else "opencode"
    fallback = os.path.join(os.path.expanduser("~"), ".opencode", "bin", exe)
    return fallback if os.path.isfile(fallback) else None


def opencode_command(exe, path, standalone=False):
    """Build the argv for `opencode api get <path>` on this platform."""
    args = ["api", "get", path]
    if standalone:
        args.append("--standalone")
    if exe.lower().endswith(".ps1"):
        # A PowerShell shim cannot be executed directly; run it via its host.
        shell = (shutil.which("pwsh") or shutil.which("powershell")
                 or "powershell")
        return [shell, "-NoProfile", "-NonInteractive",
                "-ExecutionPolicy", "Bypass", "-File", exe] + args
    return [exe] + args


def api(exe, path, standalone=False, target_dir=None):
    cmd = opencode_command(exe, path, standalone=standalone)
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True,
                              encoding="utf-8", errors="replace",
                              cwd=target_dir or None)
    except OSError as exc:
        raise RuntimeError(f"could not run `{cmd[0]}`: {exc}") from exc
    if proc.returncode != 0:
        raise RuntimeError(f"`{' '.join(cmd)}` failed:\n{proc.stderr.strip()}")
    out = proc.stdout.lstrip("\ufeff").strip()
    if not out:
        raise RuntimeError(f"`{' '.join(cmd)}` returned nothing")
    try:
        return json.loads(out)
    except json.JSONDecodeError as exc:
        raise RuntimeError(
            f"`{' '.join(cmd)}` did not return JSON:\n{out[:400]}") from exc


def model_ref(model):
    """Normalise a model reference to 'provider/model[#variant]' regardless of shape."""
    if not model:
        return None
    if isinstance(model, str):
        return model
    prov = model.get("providerID") or ""
    mid = model.get("model") or model.get("modelID") or model.get("id") or ""
    ref = mid if (not prov and "/" in mid) else f"{prov}/{mid}".strip("/")
    variant = model.get("variant")
    if ref and variant and "#" not in ref:
        ref = f"{ref}#{variant}"
    return ref or None


def section(title):
    print()
    print(bold(title))
    print(dim("-" * len(title)))


def derive_agents(documents):
    """Merge `agents` and top-level `model` across documents in precedence order.

    Used when the live agent registry is unavailable, which is the case for a
    freshly started standalone server.
    """
    declared = {}
    top_model = None
    for doc in documents:
        info = doc.get("info") or {}
        if info.get("model"):
            top_model = model_ref(info["model"])
        for name, spec in (info.get("agents") or {}).items():
            if not isinstance(spec, dict):
                continue
            if spec.get("model"):
                declared[name] = {"model": model_ref(spec["model"]),
                                  "mode": spec.get("mode"),
                                  "hidden": spec.get("hidden")}
            else:
                prev = declared.get(name) or {}
                declared[name] = {**prev,
                                  "mode": spec.get("mode", prev.get("mode")),
                                  "hidden": spec.get("hidden", prev.get("hidden"))}
    return declared, top_model


def main():
    parser = argparse.ArgumentParser(
        prog="verify_config.py",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("--dir", metavar="PATH",
                        help="inspect PATH via a private standalone server")
    parser.add_argument("--json", action="store_true",
                        help="print raw JSON (documents, agents, default_model)")
    parser.add_argument("--quiet", action="store_true",
                        help="suppress report; exit 1 if a project config shadows global")
    args = parser.parse_args()

    target_dir = None
    standalone = False
    if args.dir is not None:
        target_dir = os.path.abspath(os.path.expanduser(args.dir))
        standalone = True

    json_mode = args.json
    quiet = args.quiet

    exe = find_opencode()
    if exe is None:
        print(red(
            "error: cannot find the `opencode` CLI on PATH (looked for opencode, "
            "opencode.exe, opencode.cmd, opencode.bat, opencode.ps1 and "
            "~/.opencode/bin). Install OpenCode, or put its install "
            "directory on PATH."), file=sys.stderr)
        return 2

    try:
        cfg = api(exe, "/api/config", standalone=standalone, target_dir=target_dir)
        agents_doc = api(exe, "/api/agent", standalone=standalone, target_dir=target_dir)
        default_model = api(exe, "/api/model/default", standalone=standalone, target_dir=target_dir)
    except RuntimeError as exc:
        print(red(f"error: {exc}"), file=sys.stderr)
        return 2

    documents = [d for d in cfg if d.get("type") == "document"]
    agents = agents_doc.get("data") or []
    directory = (cfg[0].get("location", {}) if cfg else {}).get("directory") \
        or agents_doc.get("location", {}).get("directory") \
        or os.getcwd()

    overrides = [
        doc.get("path")
        for doc in documents
        if doc.get("path") is not None and norm_path(doc.get("path")) not in GLOBAL_FILES
    ]

    if json_mode:
        print(json.dumps({"directory": directory,
                          "documents": documents,
                          "agents": agents,
                          "default_model": default_model.get("data")},
                         indent=2))
        return 1 if (quiet and overrides) else 0

    if quiet:
        return 1 if overrides else 0

    # ---- header -----------------------------------------------------
    print(bold("OpenCode effective configuration"))
    print(f"  directory : {cyan(directory)}")
    if standalone:
        print(f"  mode      : {dim('standalone server bound to --dir')}")
    elif os.path.abspath(os.getcwd()) != os.path.abspath(directory):
        print(f"  {yellow('note')}      : shared service lives in {directory}, "
              f"not {os.getcwd()}")
        print(f"              {dim('use --dir . to inspect the current directory')}")

    dm = default_model.get("data") or {}
    print(f"  model     : {cyan(model_ref(dm) or '-')}  "
          f"{dim('(' + dm.get('name', '') + ')') if dm.get('name') else ''}")

    # ---- documents --------------------------------------------------
    section("Config documents (merge order, lowest to highest precedence)")
    if not documents:
        print(yellow("  no config documents loaded"))

    for i, doc in enumerate(documents):
        path = doc.get("path")
        info = doc.get("info") or {}
        label = path or f"{dim('(built-in defaults)')}"
        is_global = norm_path(path) in GLOBAL_FILES
        is_project = path is not None and not is_global

        if is_global:
            tag = green("global")
        elif is_project:
            tag = yellow("PROJECT OVERRIDE")
        else:
            tag = dim("built-in")

        print(f"  [{i}] {label}  {tag}")

        mdl = model_ref(info.get("model"))
        if mdl:
            print(f"       model         : {mdl}")
        if info.get("small_model"):
            print(f"       small_model   : {info['small_model']}  "
                  f"{yellow('(deprecated in V2)')}")
        if info.get("default_agent"):
            print(f"       default_agent : {info['default_agent']}")
        if info.get("agents"):
            print(f"       agents        : {', '.join(info['agents'])}")

    # ---- agents -----------------------------------------------------
    if agents:
        section("Agents (live registry)")
        rows = []
        for a in sorted(agents, key=lambda x: (x.get("hidden", False), x.get("id", ""))):
            ref = model_ref(a.get("model"))
            plain = ref if ref else "inherits session model"
            shown = cyan(plain) if ref else dim(plain)
            marks = []
            if a.get("hidden"):
                marks.append(dim("hidden"))
            mode = a.get("mode") or "?"
            if mode:
                marks.append(dim(mode))
            rows.append((a.get("id", ""), plain, shown, marks))
        width = max((len(r[0]) for r in rows), default=10)
        mwidth = max((len(r[1]) for r in rows), default=24)
        for name, plain, shown, marks in rows:
            pad = " " * (mwidth - len(plain))
            print(f"  {name:<{width}}  {shown}{pad}  {' '.join(marks)}")
    else:
        section("Agents (derived from the loaded documents)")
        print(dim("  the standalone registry is empty, so these are what the"))
        print(dim("  documents declare, merged in precedence order."))
        declared, top_model = derive_agents(documents)
        if not declared:
            print(yellow("  no agent definitions found"))
        rows = []
        for name in sorted(declared, key=lambda n: (declared[n].get("hidden") is True, n)):
            spec = declared[name]
            ref = spec.get("model")
            plain = ref if ref else f"top-level model ({top_model or 'unset'})"
            shown = cyan(plain) if ref else dim(plain)
            marks = []
            if spec.get("hidden"):
                marks.append(dim("hidden"))
            if spec.get("mode"):
                marks.append(dim(spec["mode"]))
            rows.append((name, plain, shown, marks))
        width = max((len(r[0]) for r in rows), default=10)
        mwidth = max((len(r[1]) for r in rows), default=24)
        for name, plain, shown, marks in rows:
            pad = " " * (mwidth - len(plain))
            print(f"  {name:<{width}}  {shown}{pad}  {' '.join(marks)}")

    # ---- diagnosis --------------------------------------------------
    section("Diagnosis")
    if overrides:
        print(yellow("  A project config shadows your global settings:"))
        for p in overrides:
            print(f"    - {p}")
        print(dim("  These load after ~/.config/opencode and win on conflict."))
    else:
        print(green("  No project config found. The global config is authoritative here."))

    # stale session note
    try:
        sessions = api(exe, "/api/session", standalone=standalone, target_dir=target_dir)
        items = sessions.get("data") if isinstance(sessions, dict) else sessions
        items = items or []
        if items:
            print(dim(f"  {len(items)} existing session(s) keep the model they were "
                      f"created with; start a new one to pick up new defaults."))
    except Exception:
        pass

    # ---- recent warnings -------------------------------------------
    if os.path.exists(LOG):
        try:
            with open(LOG, "r", encoding="utf-8", errors="replace") as fh:
                tail = list(deque(fh, maxlen=400))
        except OSError:
            tail = []
        hits = [ln.rstrip() for ln in tail
                if ("level=WARN" in ln or "level=ERROR" in ln)
                and any(k in ln.lower() for k in ("config", "agent", "model"))]
        section("Recent config warnings")
        if hits:
            for ln in hits[-6:]:
                print(f"  {yellow(ln[:200])}")
        else:
            print(green("  none"))

    print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
