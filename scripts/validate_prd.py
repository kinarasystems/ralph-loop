#!/usr/bin/env python3
import json
import sys
from pathlib import Path


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def require(condition: bool, message: str) -> None:
    if not condition:
      fail(message)


def require_type(value, expected_type, message: str) -> None:
    require(isinstance(value, expected_type), message)


def validate_acceptance_criterion(item, story_id: str, index: int) -> None:
    label = f"{story_id}.acceptanceCriteria[{index}]"
    if isinstance(item, str):
        require(item.strip() != "", f"Invalid PRD: {label} must not be empty")
        return

    require_type(item, dict, f"Invalid PRD: {label} must be a string or object")
    require_type(item.get("id"), str, f"Invalid PRD: {label}.id must be a string")
    require_type(item.get("text"), str, f"Invalid PRD: {label}.text must be a string")
    require(
        item.get("priority") in {"required", "important", "optional"},
        f"Invalid PRD: {label}.priority must be required|important|optional",
    )
    verification = item.get("verification")
    require_type(verification, dict, f"Invalid PRD: {label}.verification must be an object")
    require_type(
        verification.get("method"),
        str,
        f"Invalid PRD: {label}.verification.method must be a string",
    )
    require_type(
        verification.get("hint"),
        str,
        f"Invalid PRD: {label}.verification.hint must be a string",
    )


def validate_story(story: dict, index: int) -> None:
    label = f"userStories[{index}]"
    require_type(story, dict, f"Invalid PRD: {label} must be an object")
    for key in ("id", "title", "storyIntent", "notes"):
        require_type(story.get(key), str, f"Invalid PRD: {label}.{key} must be a string")
    require_type(
        story.get("priority"),
        int,
        f"Invalid PRD: {label}.priority must be an integer",
    )
    require(
        story.get("passes") in {False, True, "skip"},
        f"Invalid PRD: {label}.passes must be false|true|\"skip\"",
    )
    for key in ("implementationHints", "testStrategy", "risks"):
        require_type(story.get(key), list, f"Invalid PRD: {label}.{key} must be an array")
        for item_index, item in enumerate(story[key]):
            require_type(
                item,
                str,
                f"Invalid PRD: {label}.{key}[{item_index}] must be a string",
            )

    criteria = story.get("acceptanceCriteria")
    require_type(criteria, list, f"Invalid PRD: {label}.acceptanceCriteria must be an array")
    require(len(criteria) > 0, f"Invalid PRD: {label}.acceptanceCriteria must be non-empty")
    for item_index, item in enumerate(criteria):
        validate_acceptance_criterion(item, story["id"], item_index)


def validate(path: Path) -> int:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        fail(f"Invalid PRD JSON: {exc}")

    require_type(data, dict, "Invalid PRD: root must be an object")
    required_keys = {"schemaVersion", "branchName", "task", "repoContext", "userStories"}
    missing = sorted(required_keys - set(data))
    require(not missing, f"Invalid PRD: missing required keys: {', '.join(missing)}")
    require(
        data.get("schemaVersion") == "2.0",
        "Invalid PRD: schemaVersion must be \"2.0\"",
    )
    require_type(data.get("branchName"), str, "Invalid PRD: branchName must be a string")

    task = data.get("task")
    require_type(task, dict, "Invalid PRD: task must be an object")
    require_type(task.get("title"), str, "Invalid PRD: task.title must be a string")
    source = task.get("source")
    require_type(source, dict, "Invalid PRD: task.source must be an object")
    require_type(source.get("type"), str, "Invalid PRD: task.source.type must be a string")
    if source.get("issueRef") is not None:
        require_type(source.get("issueRef"), str, "Invalid PRD: task.source.issueRef must be null or a string")

    repo_context = data.get("repoContext")
    require_type(repo_context, dict, "Invalid PRD: repoContext must be an object")
    require_type(
        repo_context.get("summary"),
        str,
        "Invalid PRD: repoContext.summary must be a string",
    )
    key_files = repo_context.get("keyFiles")
    require_type(key_files, list, "Invalid PRD: repoContext.keyFiles must be an array")
    for index, item in enumerate(key_files):
        require_type(item, dict, f"Invalid PRD: repoContext.keyFiles[{index}] must be an object")
        require_type(item.get("path"), str, f"Invalid PRD: repoContext.keyFiles[{index}].path must be a string")
        require_type(
            item.get("whyItMatters"),
            str,
            f"Invalid PRD: repoContext.keyFiles[{index}].whyItMatters must be a string",
        )
    constraints = repo_context.get("constraints")
    require_type(constraints, list, "Invalid PRD: repoContext.constraints must be an array")
    for index, item in enumerate(constraints):
        require_type(item, str, f"Invalid PRD: repoContext.constraints[{index}] must be a string")

    stories = data.get("userStories")
    require_type(stories, list, "Invalid PRD: userStories must be an array")
    require(len(stories) > 0, "Invalid PRD: userStories must be a non-empty array")
    for index, story in enumerate(stories):
        validate_story(story, index)

    return len(stories)


def main() -> None:
    if len(sys.argv) != 2:
        fail("Usage: validate_prd.py <path>")
    count = validate(Path(sys.argv[1]))
    print(count)


if __name__ == "__main__":
    main()
