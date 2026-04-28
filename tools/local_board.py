#!/usr/bin/env python3
"""Small repo-local issue board for HFBTHO orchestration.

The board is intentionally boring: a committed JSON file plus command-line
operations. It gives Codex/Symphony-style workers a durable local task tracker
without requiring Linear credentials.
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path
from textwrap import shorten


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_BOARD = ROOT / "orchestration" / "local_board.json"
DEFAULT_SEED = ROOT / "orchestration" / "linear_seed_issues.tsv"
STATUSES = (
    "Backlog",
    "Ready",
    "In Progress",
    "Needs GPU Run",
    "Agent Review",
    "Human Review",
    "Blocked",
    "Milestone",
    "Done",
)


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def load_board(path: Path) -> dict[str, object]:
    if not path.exists():
        raise SystemExit(f"missing board: {path}. Run `python tools/local_board.py init` first.")
    return json.loads(path.read_text(encoding="utf-8"))


def save_board(path: Path, board: dict[str, object]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(board, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def next_issue_id(existing: list[dict[str, object]]) -> str:
    max_num = 0
    for issue in existing:
        raw_id = str(issue.get("id", ""))
        try:
            max_num = max(max_num, int(raw_id.rsplit("-", 1)[1]))
        except (IndexError, ValueError):
            continue
    return f"HFBTHO-{max_num + 1:04d}"


def find_issue(board: dict[str, object], issue_id: str) -> dict[str, object]:
    for issue in board.get("issues", []):
        if str(issue.get("id")) == issue_id:
            return issue
    raise SystemExit(f"unknown issue: {issue_id}")


def require_status(status: str) -> None:
    if status not in STATUSES:
        raise SystemExit(f"invalid status: {status}. Expected one of: {', '.join(STATUSES)}")


def add_history(issue: dict[str, object], event: str, note: str = "", actor: str | None = None) -> None:
    history = issue.setdefault("history", [])
    assert isinstance(history, list)
    history.append(
        {
            "time": utc_now(),
            "actor": actor or os.environ.get("USER") or "unknown",
            "event": event,
            "note": note,
        }
    )
    issue["updated_at"] = utc_now()


def command_init(args: argparse.Namespace) -> int:
    if args.board.exists() and not args.force:
        raise SystemExit(f"board already exists: {args.board}. Use --force to recreate it.")
    issues: list[dict[str, object]] = []
    with args.seed.open(newline="", encoding="utf-8") as handle:
        for idx, row in enumerate(csv.DictReader(handle, delimiter="\t"), start=1):
            status = row.get("initial_state", "Backlog") or "Backlog"
            require_status(status)
            issue = {
                "id": f"HFBTHO-{idx:04d}",
                "title": row["title"],
                "status": status,
                "labels": [label for label in row.get("labels", "").split(",") if label],
                "goal": row.get("goal", ""),
                "definition_of_done": row.get("definition_of_done", ""),
                "milestone": row.get("milestone", ""),
                "parent": row.get("parent_title", ""),
                "assignee": "",
                "links": [],
                "comments": [],
                "history": [],
                "created_at": utc_now(),
                "updated_at": utc_now(),
            }
            add_history(issue, "created", "seed issue", actor="local-board")
            issues.append(issue)
    board = {
        "name": "HFBTHO GPU Residency Local Board",
        "created_at": utc_now(),
        "updated_at": utc_now(),
        "statuses": list(STATUSES),
        "issues": issues,
    }
    save_board(args.board, board)
    print(f"Initialized {args.board} with {len(issues)} issues.")
    return 0


def filtered_issues(args: argparse.Namespace, board: dict[str, object]) -> list[dict[str, object]]:
    issues = list(board.get("issues", []))
    if args.status:
        issues = [issue for issue in issues if issue.get("status") == args.status]
    if args.label:
        wanted = set(args.label)
        issues = [issue for issue in issues if wanted.issubset(set(issue.get("labels", [])))]
    return issues


def print_issue_table(issues: list[dict[str, object]], limit: int | None = None) -> None:
    print("id\tstatus\tassignee\tlabels\ttitle")
    for issue in issues[:limit]:
        labels = ",".join(issue.get("labels", []))
        title = shorten(str(issue.get("title", "")), width=70, placeholder="...")
        print(f"{issue.get('id')}\t{issue.get('status')}\t{issue.get('assignee', '')}\t{labels}\t{title}")


def command_list(args: argparse.Namespace) -> int:
    board = load_board(args.board)
    issues = filtered_issues(args, board)
    print_issue_table(issues, args.limit)
    return 0


def command_next(args: argparse.Namespace) -> int:
    board = load_board(args.board)
    args.status = "Ready"
    args.label = args.label or []
    issues = filtered_issues(args, board)
    if not issues:
        print("No ready issues match the filters.")
        return 1
    print_issue_table([issues[0]])
    return 0


def command_show(args: argparse.Namespace) -> int:
    board = load_board(args.board)
    issue = find_issue(board, args.issue_id)
    print(json.dumps(issue, indent=2, sort_keys=True))
    return 0


def command_move(args: argparse.Namespace) -> int:
    require_status(args.status)
    board = load_board(args.board)
    issue = find_issue(board, args.issue_id)
    old = issue.get("status")
    issue["status"] = args.status
    add_history(issue, "status_changed", f"{old} -> {args.status}. {args.note}".strip())
    board["updated_at"] = utc_now()
    save_board(args.board, board)
    print(f"{args.issue_id}: {old} -> {args.status}")
    return 0


def command_claim(args: argparse.Namespace) -> int:
    board = load_board(args.board)
    issue = find_issue(board, args.issue_id)
    actor = args.agent or os.environ.get("CODEX_AGENT") or os.environ.get("USER") or "codex"
    old = issue.get("status")
    issue["status"] = "In Progress"
    issue["assignee"] = actor
    add_history(issue, "claimed", f"{old} -> In Progress", actor=actor)
    board["updated_at"] = utc_now()
    save_board(args.board, board)
    print(f"{args.issue_id}: claimed by {actor}")
    return 0


def command_create(args: argparse.Namespace) -> int:
    require_status(args.status)
    board = load_board(args.board)
    issues = board.setdefault("issues", [])
    assert isinstance(issues, list)
    issue = {
        "id": next_issue_id(issues),
        "title": args.title,
        "status": args.status,
        "labels": args.label or [],
        "goal": args.goal,
        "definition_of_done": args.done,
        "parent": args.parent or "",
        "assignee": "",
        "links": [],
        "comments": [],
        "history": [],
        "created_at": utc_now(),
        "updated_at": utc_now(),
    }
    add_history(issue, "created", "manual local-board create")
    issues.append(issue)
    board["updated_at"] = utc_now()
    save_board(args.board, board)
    print(f"Created {issue['id']}: {issue['title']}")
    return 0


def command_comment(args: argparse.Namespace) -> int:
    board = load_board(args.board)
    issue = find_issue(board, args.issue_id)
    comments = issue.setdefault("comments", [])
    assert isinstance(comments, list)
    actor = args.actor or os.environ.get("USER") or "unknown"
    comments.append({"time": utc_now(), "actor": actor, "message": args.message})
    add_history(issue, "commented", actor=actor)
    board["updated_at"] = utc_now()
    save_board(args.board, board)
    print(f"Commented on {args.issue_id}.")
    return 0


def command_export_markdown(args: argparse.Namespace) -> int:
    board = load_board(args.board)
    lines = [f"# {board.get('name', 'Local Board')}", ""]
    for status in STATUSES:
        issues = [issue for issue in board.get("issues", []) if issue.get("status") == status]
        lines.append(f"## {status}")
        lines.append("")
        if not issues:
            lines.append("_No issues._")
            lines.append("")
            continue
        for issue in issues:
            labels = ", ".join(issue.get("labels", []))
            assignee = f" assignee={issue.get('assignee')}" if issue.get("assignee") else ""
            lines.append(f"- `{issue.get('id')}` {issue.get('title')} [{labels}]{assignee}")
        lines.append("")
    args.output.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {args.output}")
    return 0


def add_common(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--board", type=Path, default=DEFAULT_BOARD, help=f"Board JSON. Default: {DEFAULT_BOARD}")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    init = sub.add_parser("init", help="Initialize the local board from the seed TSV.")
    add_common(init)
    init.add_argument("--seed", type=Path, default=DEFAULT_SEED, help=f"Seed TSV. Default: {DEFAULT_SEED}")
    init.add_argument("--force", action="store_true", help="Overwrite an existing board.")
    init.set_defaults(func=command_init)

    list_parser = sub.add_parser("list", help="List issues.")
    add_common(list_parser)
    list_parser.add_argument("--status", choices=STATUSES)
    list_parser.add_argument("--label", action="append", help="Require label. Repeatable.")
    list_parser.add_argument("--limit", type=int)
    list_parser.set_defaults(func=command_list)

    next_parser = sub.add_parser("next", help="Show the next ready issue.")
    add_common(next_parser)
    next_parser.add_argument("--label", action="append", help="Require label. Repeatable.")
    next_parser.set_defaults(func=command_next)

    show = sub.add_parser("show", help="Show one issue as JSON.")
    add_common(show)
    show.add_argument("issue_id")
    show.set_defaults(func=command_show)

    move = sub.add_parser("move", help="Move an issue to a new status.")
    add_common(move)
    move.add_argument("issue_id")
    move.add_argument("status", choices=STATUSES)
    move.add_argument("--note", default="")
    move.set_defaults(func=command_move)

    claim = sub.add_parser("claim", help="Claim an issue and move it to In Progress.")
    add_common(claim)
    claim.add_argument("issue_id")
    claim.add_argument("--agent", default="")
    claim.set_defaults(func=command_claim)

    create = sub.add_parser("create", help="Create a new issue.")
    add_common(create)
    create.add_argument("--title", required=True)
    create.add_argument("--goal", default="")
    create.add_argument("--done", default="")
    create.add_argument("--status", choices=STATUSES, default="Backlog")
    create.add_argument("--label", action="append", default=[])
    create.add_argument("--parent", default="")
    create.set_defaults(func=command_create)

    comment = sub.add_parser("comment", help="Add a comment to an issue.")
    add_common(comment)
    comment.add_argument("issue_id")
    comment.add_argument("--message", required=True)
    comment.add_argument("--actor", default="")
    comment.set_defaults(func=command_comment)

    export_md = sub.add_parser("export-markdown", help="Export the board as Markdown.")
    add_common(export_md)
    export_md.add_argument("--output", type=Path, default=ROOT / "orchestration" / "local_board.md")
    export_md.set_defaults(func=command_export_markdown)

    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
