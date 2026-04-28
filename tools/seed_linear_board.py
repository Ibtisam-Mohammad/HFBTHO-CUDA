#!/usr/bin/env python3
"""Seed the HFBTHO Linear board used by Symphony.

The script is intentionally idempotent: re-running it should reuse the same
project, states, labels, and issues instead of creating duplicates. The Linear
API token is read only from the environment and is never written to disk.
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import re
import sys
import textwrap
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SEED = ROOT / "orchestration" / "linear_seed_issues.tsv"
DEFAULT_LABELS = ROOT / "orchestration" / "linear_labels.md"
DEFAULT_MILESTONES = ROOT / "orchestration" / "linear_milestones.tsv"
DEFAULT_ENDPOINT = "https://api.linear.app/graphql"


STATE_SPECS: dict[str, tuple[str, str, float]] = {
    "Backlog": ("backlog", "#95A2B3", 0.0),
    "Ready": ("unstarted", "#26B5CE", 1.0),
    "In Progress": ("started", "#5E6AD2", 2.0),
    "Needs GPU Run": ("started", "#F2C94C", 3.0),
    "Agent Review": ("started", "#BB87FC", 4.0),
    "Human Review": ("unstarted", "#F2994A", 5.0),
    "Blocked": ("unstarted", "#EB5757", 6.0),
    "Milestone": ("unstarted", "#4F4F4F", 7.0),
    "Done": ("completed", "#00B37E", 8.0),
}


LABEL_COLORS: dict[str, str] = {
    "discovery": "#26B5CE",
    "implementation": "#5E6AD2",
    "validation": "#00B37E",
    "docs": "#95A2B3",
    "gogny": "#B87333",
    "gpu-local-required": "#EB5757",
    "cloud-ok": "#56CCF2",
    "serial-only": "#F2C94C",
    "high-risk": "#D92D20",
    "publishability": "#9B51E0",
    "blocked-by-baseline": "#F2994A",
    "performance": "#2F80ED",
    "correctness": "#27AE60",
    "fallback-policy": "#8E7CC3",
    "milestone": "#4F4F4F",
    "phase-0": "#6FCF97",
    "phase-1": "#56CCF2",
    "phase-2": "#2F80ED",
    "phase-3": "#00B37E",
    "phase-4": "#27AE60",
    "phase-5": "#F2C94C",
    "phase-6": "#EB5757",
    "phase-7": "#F2994A",
    "phase-8": "#9B51E0",
    "phase-9": "#BB87FC",
    "phase-10": "#8E7CC3",
    "force-family": "#B87333",
    "coulomb": "#EB5757",
    "constraints": "#F2994A",
    "blocking": "#9B51E0",
    "finite-temperature": "#BB87FC",
    "restart": "#8E7CC3",
    "instrumentation": "#56CCF2",
    "hfbdiag": "#2F80ED",
    "broyden": "#27AE60",
    "field-fusion": "#F2C94C",
    "promotion-gate": "#D92D20",
    "memory-budget": "#95A2B3",
}


@dataclass(frozen=True)
class SeedMilestone:
    name: str
    description: str


@dataclass(frozen=True)
class SeedIssue:
    title: str
    labels: list[str]
    initial_state: str
    milestone: str | None
    parent_title: str | None
    goal: str
    definition_of_done: str


class LinearClient:
    def __init__(self, api_key: str, endpoint: str = DEFAULT_ENDPOINT) -> None:
        self.api_key = api_key
        self.endpoint = endpoint

    def graphql(self, query: str, variables: dict[str, Any] | None = None) -> dict[str, Any]:
        payload = json.dumps({"query": query, "variables": variables or {}}).encode("utf-8")
        request = urllib.request.Request(
            self.endpoint,
            data=payload,
            headers={
                "Authorization": self.api_key,
                "Content-Type": "application/json",
            },
            method="POST",
        )

        try:
            with urllib.request.urlopen(request, timeout=45) as response:
                body = response.read().decode("utf-8")
        except urllib.error.HTTPError as exc:
            body = exc.read().decode("utf-8", errors="replace")
            raise RuntimeError(f"Linear GraphQL HTTP {exc.code}: {body}") from exc
        except urllib.error.URLError as exc:
            raise RuntimeError(f"Linear GraphQL request failed: {exc.reason}") from exc

        decoded = json.loads(body)
        if decoded.get("errors"):
            raise RuntimeError("Linear GraphQL errors: " + json.dumps(decoded["errors"], indent=2))
        return decoded["data"]


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--team-key", default="HFB", help="Linear team key to seed.")
    parser.add_argument("--project-name", default="HFBTHO GPU Residency", help="Linear project name.")
    parser.add_argument("--seed", type=Path, default=DEFAULT_SEED, help="TSV issue seed file.")
    parser.add_argument("--milestones", type=Path, default=DEFAULT_MILESTONES, help="TSV milestone seed file.")
    parser.add_argument("--labels", type=Path, default=DEFAULT_LABELS, help="Markdown label definition file.")
    parser.add_argument("--endpoint", default=DEFAULT_ENDPOINT, help="Linear GraphQL endpoint.")
    parser.add_argument("--dry-run", action="store_true", help="Validate inputs without mutating Linear.")
    return parser.parse_args(argv)


def load_label_descriptions(path: Path) -> dict[str, str]:
    labels: dict[str, str] = {}
    pattern = re.compile(r"^-\s+`([^`]+)`:\s*(.+?)\s*$")
    for line in path.read_text(encoding="utf-8").splitlines():
        match = pattern.match(line)
        if match:
            labels[match.group(1).strip()] = match.group(2).strip()
    return labels


def load_seed_issues(path: Path) -> list[SeedIssue]:
    with path.open("r", encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle, delimiter="\t")
        required = {"title", "labels", "initial_state", "goal", "definition_of_done"}
        missing = required.difference(reader.fieldnames or [])
        if missing:
            raise ValueError(f"{path} is missing required columns: {sorted(missing)}")

        issues: list[SeedIssue] = []
        for row_number, row in enumerate(reader, start=2):
            title = require_cell(row, "title", row_number)
            labels = [item.strip() for item in require_cell(row, "labels", row_number).split(",") if item.strip()]
            initial_state = require_cell(row, "initial_state", row_number)
            milestone = optional_cell(row, "milestone")
            parent_title = optional_cell(row, "parent_title")
            goal = require_cell(row, "goal", row_number)
            definition_of_done = require_cell(row, "definition_of_done", row_number)
            issues.append(SeedIssue(title, labels, initial_state, milestone, parent_title, goal, definition_of_done))
        return issues


def load_seed_milestones(path: Path) -> list[SeedMilestone]:
    with path.open("r", encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle, delimiter="\t")
        required = {"name", "description"}
        missing = required.difference(reader.fieldnames or [])
        if missing:
            raise ValueError(f"{path} is missing required columns: {sorted(missing)}")

        milestones: list[SeedMilestone] = []
        for row_number, row in enumerate(reader, start=2):
            milestones.append(
                SeedMilestone(
                    name=require_cell(row, "name", row_number),
                    description=require_cell(row, "description", row_number),
                )
            )
        return milestones


def require_cell(row: dict[str, str], name: str, row_number: int) -> str:
    value = (row.get(name) or "").strip()
    if not value:
        raise ValueError(f"seed row {row_number} has empty {name!r}")
    return value


def optional_cell(row: dict[str, str], name: str) -> str | None:
    value = (row.get(name) or "").strip()
    return value or None


def query_team(client: LinearClient, team_key: str) -> dict[str, Any]:
    data = client.graphql(
        """
        query SeedLinearTeam($teamKey: String!) {
          teams(filter: {key: {eq: $teamKey}}, first: 1) {
            nodes {
              id
              key
              name
            }
          }
        }
        """,
        {"teamKey": team_key},
    )
    nodes = data["teams"]["nodes"]
    if not nodes:
        raise RuntimeError(f"Linear team with key {team_key!r} was not found")
    return nodes[0]


def query_states(client: LinearClient, team_id: str) -> dict[str, dict[str, Any]]:
    data = client.graphql(
        """
        query SeedLinearStates {
          workflowStates(first: 100) {
            nodes {
              id
              name
              type
              color
              position
              team {
                id
                key
              }
            }
          }
        }
        """
    )
    states: dict[str, dict[str, Any]] = {}
    for state in data["workflowStates"]["nodes"]:
        team = state.get("team") or {}
        if team.get("id") == team_id:
            states[state["name"]] = state
    return states


def query_labels(client: LinearClient, team_id: str) -> dict[str, dict[str, Any]]:
    data = client.graphql(
        """
        query SeedLinearLabels {
          issueLabels(first: 100) {
            nodes {
              id
              name
              description
              color
              team {
                id
                key
              }
            }
          }
        }
        """
    )
    labels: dict[str, dict[str, Any]] = {}
    for label in data["issueLabels"]["nodes"]:
        team = label.get("team")
        if team is None or team.get("id") == team_id:
            labels[label["name"]] = label
    return labels


def query_projects(client: LinearClient, team_id: str, project_name: str) -> dict[str, dict[str, Any]]:
    data = client.graphql(
        """
        query SeedLinearProjects($projectName: String!) {
          projects(filter: {name: {eq: $projectName}}, first: 10) {
            nodes {
              id
              name
              slugId
              url
              state
              teams {
                nodes {
                  id
                  key
                }
              }
            }
          }
        }
        """,
        {"projectName": project_name},
    )
    projects: dict[str, dict[str, Any]] = {}
    for project in data["projects"]["nodes"]:
        team_ids = {team["id"] for team in project["teams"]["nodes"]}
        if team_id in team_ids:
            projects[project["name"]] = project
    return projects


def query_project_issues(client: LinearClient, project_id: str) -> dict[str, dict[str, Any]]:
    data = client.graphql(
        """
        query SeedLinearProjectIssues($projectId: ID!, $after: String) {
          issues(filter: {project: {id: {eq: $projectId}}}, first: 100, after: $after) {
            nodes {
              id
              identifier
              title
              url
              state {
                id
                name
              }
              labels {
                nodes {
                  id
                  name
                }
              }
              parent {
                id
                title
              }
              projectMilestone {
                id
                name
              }
              project {
                id
              }
            }
            pageInfo {
              hasNextPage
              endCursor
            }
          }
        }
        """,
        {"projectId": project_id, "after": None},
    )
    issues: dict[str, dict[str, Any]] = {}
    page = data["issues"]
    for issue in page["nodes"]:
        issues[issue["title"]] = issue

    while page["pageInfo"]["hasNextPage"]:
        data = client.graphql(
            """
            query SeedLinearProjectIssues($projectId: ID!, $after: String) {
              issues(filter: {project: {id: {eq: $projectId}}}, first: 100, after: $after) {
                nodes {
                  id
                  identifier
                  title
                  url
                  state {
                    id
                    name
                  }
                  labels {
                    nodes {
                      id
                      name
                    }
                  }
                  parent {
                    id
                    title
                  }
                  projectMilestone {
                    id
                    name
                  }
                  project {
                    id
                  }
                }
                pageInfo {
                  hasNextPage
                  endCursor
                }
              }
            }
            """,
            {"projectId": project_id, "after": page["pageInfo"]["endCursor"]},
        )
        page = data["issues"]
        for issue in page["nodes"]:
            issues[issue["title"]] = issue

    return issues


def query_project_milestones(client: LinearClient, project_id: str) -> dict[str, dict[str, Any]]:
    data = client.graphql(
        """
        query SeedLinearProjectMilestones($projectId: ID!) {
          projectMilestones(filter: {project: {id: {eq: $projectId}}}, first: 100) {
            nodes {
              id
              name
              description
              targetDate
              project {
                id
              }
            }
          }
        }
        """,
        {"projectId": project_id},
    )
    return {milestone["name"]: milestone for milestone in data["projectMilestones"]["nodes"]}


def ensure_states(
    client: LinearClient,
    team_id: str,
    seed_issues: list[SeedIssue],
    dry_run: bool,
) -> tuple[dict[str, dict[str, Any]], list[str], list[str]]:
    states = query_states(client, team_id)
    required_state_names = sorted({issue.initial_state for issue in seed_issues}.union(STATE_SPECS))
    created: list[str] = []
    reused: list[str] = []

    for name in required_state_names:
        if name in states:
            reused.append(name)
            continue

        if name not in STATE_SPECS:
            raise RuntimeError(f"No STATE_SPECS entry for required state {name!r}")

        state_type, color, position = STATE_SPECS[name]
        if dry_run:
            created.append(name)
            continue

        data = client.graphql(
            """
            mutation SeedLinearState($input: WorkflowStateCreateInput!) {
              workflowStateCreate(input: $input) {
                success
                workflowState {
                  id
                  name
                  type
                  color
                  position
                }
              }
            }
            """,
            {
                "input": {
                    "teamId": team_id,
                    "name": name,
                    "type": state_type,
                    "color": color,
                    "position": position,
                }
            },
        )
        created_state = data["workflowStateCreate"]["workflowState"]
        states[created_state["name"]] = created_state
        created.append(name)

    return states, created, reused


def ensure_labels(
    client: LinearClient,
    team_id: str,
    label_descriptions: dict[str, str],
    seed_issues: list[SeedIssue],
    dry_run: bool,
) -> tuple[dict[str, dict[str, Any]], list[str], list[str]]:
    labels = query_labels(client, team_id)
    required_labels = sorted({label for issue in seed_issues for label in issue.labels}.union(label_descriptions))
    created: list[str] = []
    reused: list[str] = []

    for name in required_labels:
        if name in labels:
            reused.append(name)
            continue

        if dry_run:
            created.append(name)
            continue

        data = client.graphql(
            """
            mutation SeedLinearLabel($input: IssueLabelCreateInput!) {
              issueLabelCreate(input: $input) {
                success
                issueLabel {
                  id
                  name
                  description
                  color
                }
              }
            }
            """,
            {
                "input": {
                    "teamId": team_id,
                    "name": name,
                    "description": label_descriptions.get(name, "HFBTHO GPU residency label."),
                    "color": LABEL_COLORS.get(name, "#95A2B3"),
                }
            },
        )
        created_label = data["issueLabelCreate"]["issueLabel"]
        labels[created_label["name"]] = created_label
        created.append(name)

    return labels, created, reused


def ensure_project(
    client: LinearClient,
    team_id: str,
    project_name: str,
    dry_run: bool,
) -> tuple[dict[str, Any], bool]:
    projects = query_projects(client, team_id, project_name)
    if project_name in projects:
        return projects[project_name], False

    if dry_run:
        return {"id": "<dry-run>", "name": project_name, "slugId": "<dry-run>", "url": "<dry-run>"}, True

    description = (
        "Long-horizon board for the HFBTHO finite-range Gogny GPU residency effort. "
        "Issues are seeded from the repository orchestration files and are intended "
        "for Symphony/Codex execution with serialized GPU validation."
    )
    data = client.graphql(
        """
        mutation SeedLinearProject($input: ProjectCreateInput!) {
          projectCreate(input: $input) {
            success
            project {
              id
              name
              slugId
              url
              state
            }
          }
        }
        """,
        {"input": {"name": project_name, "teamIds": [team_id], "description": description}},
    )
    return data["projectCreate"]["project"], True


def ensure_milestones(
    client: LinearClient,
    project: dict[str, Any],
    seed_milestones: list[SeedMilestone],
    dry_run: bool,
) -> tuple[dict[str, dict[str, Any]], list[str], list[str]]:
    milestones = {} if dry_run else query_project_milestones(client, project["id"])
    created: list[str] = []
    reused: list[str] = []

    for seed in seed_milestones:
        if seed.name in milestones:
            reused.append(seed.name)
            continue

        if dry_run:
            milestones[seed.name] = {"id": f"<dry-run:{seed.name}>", "name": seed.name}
            created.append(seed.name)
            continue

        data = client.graphql(
            """
            mutation SeedLinearMilestone($input: ProjectMilestoneCreateInput!) {
              projectMilestoneCreate(input: $input) {
                success
                projectMilestone {
                  id
                  name
                  description
                }
              }
            }
            """,
            {
                "input": {
                    "projectId": project["id"],
                    "name": seed.name,
                    "description": seed.description,
                }
            },
        )
        milestone = data["projectMilestoneCreate"]["projectMilestone"]
        milestones[milestone["name"]] = milestone
        created.append(seed.name)

    return milestones, created, reused


def ensure_issues(
    client: LinearClient,
    team_id: str,
    project: dict[str, Any],
    states: dict[str, dict[str, Any]],
    labels: dict[str, dict[str, Any]],
    milestones: dict[str, dict[str, Any]],
    seed_issues: list[SeedIssue],
    dry_run: bool,
) -> tuple[list[dict[str, str]], list[dict[str, str]], list[dict[str, str]]]:
    existing = {} if dry_run else query_project_issues(client, project["id"])
    created: list[dict[str, str]] = []
    skipped: list[dict[str, str]] = []
    updated: list[dict[str, str]] = []

    for seed in seed_issues:
        state = states.get(seed.initial_state)
        if not state:
            raise RuntimeError(f"Missing Linear state {seed.initial_state!r} for issue {seed.title!r}")

        label_ids = []
        for label_name in seed.labels:
            label = labels.get(label_name)
            if not label:
                raise RuntimeError(f"Missing Linear label {label_name!r} for issue {seed.title!r}")
            label_ids.append(label["id"])

        milestone_id = None
        if seed.milestone:
            milestone = milestones.get(seed.milestone)
            if not milestone:
                raise RuntimeError(f"Missing Linear milestone {seed.milestone!r} for issue {seed.title!r}")
            milestone_id = milestone["id"]

        parent_id = None
        if seed.parent_title:
            parent = existing.get(seed.parent_title)
            if not parent:
                raise RuntimeError(f"Parent issue {seed.parent_title!r} must appear before {seed.title!r}")
            parent_id = parent["id"]

        issue_input = {
            "teamId": team_id,
            "projectId": project["id"],
            "stateId": state["id"],
            "labelIds": label_ids,
            "title": seed.title,
            "description": issue_description(seed),
        }
        if milestone_id:
            issue_input["projectMilestoneId"] = milestone_id
        if parent_id:
            issue_input["parentId"] = parent_id

        if seed.title in existing:
            issue = existing[seed.title]
            update_input = existing_issue_update_input(issue, seed, state["id"], label_ids, milestone_id, parent_id)
            if dry_run or not update_input:
                skipped.append(summary_issue(issue, seed.title))
                continue

            data = client.graphql(
                """
                mutation UpdateLinearIssue($id: String!, $input: IssueUpdateInput!) {
                  issueUpdate(id: $id, input: $input) {
                    success
                    issue {
                      id
                      identifier
                      title
                      url
                      state {
                        name
                      }
                    }
                  }
                }
                """,
                {"id": issue["id"], "input": update_input},
            )
            issue = data["issueUpdate"]["issue"]
            existing[seed.title] = issue
            updated.append(summary_issue(issue, seed.title))
            continue

        if dry_run:
            created.append({"identifier": "<dry-run>", "title": seed.title, "state": seed.initial_state, "url": ""})
            continue

        data = client.graphql(
            """
            mutation SeedLinearIssue($input: IssueCreateInput!) {
              issueCreate(input: $input) {
                success
                issue {
                  id
                  identifier
                  title
                  url
                  state {
                    name
                  }
                }
              }
            }
            """,
            {
                "input": issue_input
            },
        )
        issue = data["issueCreate"]["issue"]
        existing[seed.title] = issue
        created.append(
            {
                "identifier": issue["identifier"],
                "title": issue["title"],
                "state": issue["state"]["name"],
                "url": issue["url"],
            }
        )

    return created, skipped, updated


def existing_issue_update_input(
    issue: dict[str, Any],
    seed: SeedIssue,
    state_id: str,
    label_ids: list[str],
    milestone_id: str | None,
    parent_id: str | None,
) -> dict[str, Any]:
    update: dict[str, Any] = {}

    if seed.initial_state == "Milestone" and (issue.get("state") or {}).get("id") != state_id:
        update["stateId"] = state_id

    existing_label_ids = {label["id"] for label in ((issue.get("labels") or {}).get("nodes") or [])}
    desired_label_ids = set(label_ids)
    if existing_label_ids != desired_label_ids:
        update["labelIds"] = label_ids

    existing_milestone_id = (issue.get("projectMilestone") or {}).get("id")
    if milestone_id and existing_milestone_id != milestone_id:
        update["projectMilestoneId"] = milestone_id

    existing_parent_id = (issue.get("parent") or {}).get("id")
    if parent_id and existing_parent_id != parent_id:
        update["parentId"] = parent_id

    return update


def summary_issue(issue: dict[str, Any], title: str) -> dict[str, str]:
    return {
        "identifier": issue.get("identifier", ""),
        "title": title,
        "state": (issue.get("state") or {}).get("name", ""),
        "url": issue.get("url", ""),
    }


def issue_description(seed: SeedIssue) -> str:
    roadmap_lines = []
    if seed.milestone:
        roadmap_lines.append(f"- Roadmap milestone: `{seed.milestone}`.")
    if seed.parent_title:
        roadmap_lines.append(f"- Parent control issue: `{seed.parent_title}`.")
    roadmap_block = "\n".join(roadmap_lines) if roadmap_lines else "- Roadmap milestone: not assigned."

    return textwrap.dedent(
        f"""\
        ## Goal

        {seed.goal}

        ## Definition of Done

        {seed.definition_of_done}

        ## Symphony Notes

        - Source: `orchestration/linear_seed_issues.tsv`.
        {roadmap_block}
        - Follow `WORKFLOW.md` before changing source.
        - Use serialized GPU validation through `tools/gpu_serial_run.py` for GPU-local work.
        - Update `GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md` or explain why no roadmap change was needed.
        - Do not mark complete without correctness, residency, wall-time, and evidence-path notes appropriate to the issue.
        """
    )


def print_summary(
    team: dict[str, Any],
    project: dict[str, Any],
    project_created: bool,
    states_created: list[str],
    states_reused: list[str],
    labels_created: list[str],
    labels_reused: list[str],
    milestones_created: list[str],
    milestones_reused: list[str],
    issues_created: list[dict[str, str]],
    issues_skipped: list[dict[str, str]],
    issues_updated: list[dict[str, str]],
) -> None:
    print(f"Team: {team['key']} ({team['name']})")
    print(f"Project: {project['name']} slugId={project['slugId']} url={project['url']}")
    print(f"Project action: {'created' if project_created else 'reused'}")
    print(f"States: created={len(states_created)} reused={len(states_reused)}")
    if states_created:
        print("  created states: " + ", ".join(states_created))
    print(f"Labels: created={len(labels_created)} reused={len(labels_reused)}")
    if labels_created:
        print("  created labels: " + ", ".join(labels_created))
    print(f"Milestones: created={len(milestones_created)} reused={len(milestones_reused)}")
    if milestones_created:
        print("  created milestones: " + ", ".join(milestones_created))
    print(
        f"Issues: created={len(issues_created)} updated={len(issues_updated)} "
        f"skipped_existing={len(issues_skipped)}"
    )
    for issue in issues_created:
        print(f"  created {issue['identifier']}: {issue['title']} [{issue['state']}]")
    for issue in issues_updated:
        print(f"  updated {issue['identifier']}: {issue['title']} [{issue['state']}]")
    for issue in issues_skipped:
        print(f"  skipped {issue['identifier']}: {issue['title']} [{issue['state']}]")


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    api_key = os.environ.get("LINEAR_API_KEY")
    if not api_key and not args.dry_run:
        print("error: LINEAR_API_KEY must be set in the environment", file=sys.stderr)
        return 2

    label_descriptions = load_label_descriptions(args.labels)
    seed_milestones = load_seed_milestones(args.milestones)
    seed_issues = load_seed_issues(args.seed)
    milestone_names = {milestone.name for milestone in seed_milestones}
    missing_milestones = sorted({issue.milestone for issue in seed_issues if issue.milestone}.difference(milestone_names))
    if missing_milestones:
        print("error: seed issues reference missing milestones: " + ", ".join(missing_milestones), file=sys.stderr)
        return 2
    missing_label_descriptions = sorted(
        {label for issue in seed_issues for label in issue.labels}.difference(label_descriptions)
    )
    if missing_label_descriptions:
        print(
            "warning: labels missing descriptions: " + ", ".join(missing_label_descriptions),
            file=sys.stderr,
        )

    if args.dry_run:
        print(
            f"Dry run: {len(seed_milestones)} milestones, {len(seed_issues)} issues, "
            f"and {len(label_descriptions)} labels parse cleanly."
        )
        return 0

    client = LinearClient(api_key=api_key or "", endpoint=args.endpoint)
    team = query_team(client, args.team_key)
    project, project_created = ensure_project(client, team["id"], args.project_name, args.dry_run)
    states, states_created, states_reused = ensure_states(client, team["id"], seed_issues, args.dry_run)
    labels, labels_created, labels_reused = ensure_labels(
        client, team["id"], label_descriptions, seed_issues, args.dry_run
    )
    milestones, milestones_created, milestones_reused = ensure_milestones(
        client, project, seed_milestones, args.dry_run
    )
    issues_created, issues_skipped, issues_updated = ensure_issues(
        client, team["id"], project, states, labels, milestones, seed_issues, args.dry_run
    )
    print_summary(
        team,
        project,
        project_created,
        states_created,
        states_reused,
        labels_created,
        labels_reused,
        milestones_created,
        milestones_reused,
        issues_created,
        issues_skipped,
        issues_updated,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
