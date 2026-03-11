# k8s-log-analyzer

A small Bash utility to fetch logs from a running Kubernetes / OpenShift pod (supports `oc` and `kubectl`) and perform basic automated error detection and summarization.

This repository contains `k8s-log-analyzer.sh`, a portable script to help quickly gather and inspect recent pod logs, extract surrounding context for errors, and provide a short human-readable summary and suggested causes.

This project was implemented using ideas from and adapted with reference to: https://github.com/nikkycrown/Bashscript_for_log

## Features
- Resolve a pod by full or partial name and confirm running status
- Support for `oc` (OpenShift) or `kubectl` (Kubernetes) — automatic detection
- Optional container selection using `-c` when pods have multiple containers
- Inspect the last N lines (default 500) of logs
- Scan logs for common error patterns (`ERROR`, `Exception`, `Failed`, `Crash`, `Timeout`, `Connection refused`) and print matching contexts
- Optionally filter logs with custom grep regex
- Save fetched logs and matched contexts to temporary files or a user-specified output file
- Print a concise summary and suggested causes for common failure patterns

## Requirements
- Bash (POSIX-compatible)
- One of: `oc` (OpenShift CLI) or `kubectl` available in `PATH`
- Network/API access to the target cluster and permission to `get pods` and `logs` in the target namespace

Note: The script runs client-side and writes temporary files to `/tmp` by default. Review temporary file locations and permissions if running in a shared environment.

## Files
- `k8s-log-analyzer.sh` — main script (make executable with `chmod +x`).

## Usage
Make the script executable if needed:

```bash
chmod +x /workspace/k8s-log-analyzer.sh
```

Basic invocation:

```bash
/workspace/k8s-log-analyzer.sh -n my-namespace -p podpartial
```

Options:
- `-n NAMESPACE` : target namespace (required)
- `-p POD` : pod full name or partial to match (required)
- `-c CONTAINER` : container name inside the pod (optional)
- `-l LINES` : number of lines to tail (default 500)
- `-g GREP` : additional grep regex to pre-filter logs (optional)
- `-o OUTFILE` : save fetched logs to this file (optional)
- `--auto` : if multiple running pods match, auto-select the first
- `-h|--help` : show help

Examples:

- Inspect last 500 lines from a pod whose name contains `api` in namespace `production`:

```bash
/workspace/k8s-log-analyzer.sh -n production -p api
```

- Inspect last 1000 lines for a specific container and save logs to `logs.txt`:

```bash
/workspace/k8s-log-analyzer.sh -n ops -p web-frontend -c frontend -l 1000 -o logs.txt
```

- Filter for timeouts or connection refused using grep regex:

```bash
/workspace/k8s-log-analyzer.sh -n myns -p myapp -g "timeout|refused"
```

## Output
The script prints:
- Resolved pod name and namespace
- Which container (if provided)
- Where the fetched logs and matching contexts are saved (temporary files or `-o OUTFILE`)
- A numbered set of matching contexts with surrounding lines for quick inspection
- A pattern count summary for the common error patterns
- Suggested possible causes for the detected patterns

Temporary files are created in `/tmp` (e.g. `/tmp/k8slogs.XXXXXX` and `/tmp/k8slogs.matches.XXXXXX`). Keep or copy these files to persistent storage if you need long-term analysis.

## Troubleshooting
- If the script reports "neither 'oc' nor 'kubectl' found in PATH", ensure one of those CLIs is installed and authenticated against the cluster.
- If no pods match the partial name, increase specificity or verify the namespace with `kubectl get pods -n <namespace>`.
- If `logs` returns empty, check RBAC permissions and container restart behavior (for init containers or completed jobs the `logs` command may behave differently).

## Security & Privacy
- Logs may contain sensitive data (secrets, PII). Avoid saving or sharing logs publicly. Redact or sanitize logs before sharing.

## Contributing
Contributions welcome — open an issue or submit a pull request. Suggested improvements:
- Add JSON/CSV output mode for automated pipelines
- Add configurable context line count around matches
- Add support for retrieving previous container logs via `--previous`
- Add unit/integration tests for parsing heuristics

## License
This repository is provided as-is. If you plan to publish or distribute the script, choose an appropriate license and add a `LICENSE` file. (No license is included by default in this workspace.)

## Credits
- Based on and inspired by: https://github.com/nikkycrown/Bashscript_for_log

---
If you want, I can:
- initialize a `git` repository in the workspace and create `main` branch,
- create a `.gitignore`,
- commit the files, and
- push to a GitHub repo if you provide the target repo URL or authenticate `gh` here.
