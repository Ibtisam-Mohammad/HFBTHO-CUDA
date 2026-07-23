#!/usr/bin/env python3
"""Generate the C ABI table for the CPU GPU fail-fast backend."""

from __future__ import annotations

import argparse
import difflib
import os
import re
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

@dataclass(frozen=True)
class Declaration:
    c_base: str
    value: bool
    array: bool

    def parameter_type(self) -> str:
        if self.c_base == "void *":
            return "void *" if self.value and not self.array else "void **"
        if self.value and not self.array:
            return self.c_base
        return f"{self.c_base} *"


@dataclass(frozen=True)
class Binding:
    name: str
    return_type: str
    arguments: tuple[tuple[str, str], ...]


TYPE_MAP = {
    ("integer", "c_int"): "int",
    ("integer", "c_long_long"): "long long",
    ("real", "c_double"): "double",
    ("logical", "c_bool"): "_Bool",
    ("character", "c_char"): "char",
    ("type", "c_ptr"): "void *",
}


def _strip_comment(line: str) -> str:
    quote: str | None = None
    index = 0
    while index < len(line):
        char = line[index]
        if quote is not None:
            if char == quote:
                if index + 1 < len(line) and line[index + 1] == quote:
                    index += 2
                    continue
                quote = None
        elif char in ("'", '"'):
            quote = char
        elif char == "!":
            return line[:index]
        index += 1
    return line


def logical_lines(source: str) -> list[str]:
    statements: list[str] = []
    current = ""
    continuing = False
    for raw_line in source.splitlines():
        line = _strip_comment(raw_line).strip()
        if not line:
            continue
        if continuing and line.startswith("&"):
            line = line[1:].lstrip()
        continuing = line.endswith("&")
        if continuing:
            line = line[:-1].rstrip()
        current = f"{current} {line}".strip() if current else line
        if not continuing:
            statements.append(current)
            current = ""
    if current:
        raise ValueError("unterminated Fortran continuation")
    return statements


def _split_entities(payload: str) -> list[str]:
    entities: list[str] = []
    start = 0
    depth = 0
    for index, char in enumerate(payload):
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
        elif char == "," and depth == 0:
            entities.append(payload[start:index].strip())
            start = index + 1
    entities.append(payload[start:].strip())
    return [entity for entity in entities if entity]


def _parse_declaration(statement: str) -> tuple[Declaration, list[str]] | None:
    match = re.match(
        r"^(integer|real|logical|character|type)\s*\(\s*(?:kind\s*=\s*)?([a-z0-9_]+)\s*\)"
        r"(?P<attributes>.*?)::(?P<entities>.*)$",
        statement,
        re.IGNORECASE,
    )
    if match is None:
        return None
    category = match.group(1).lower()
    kind = match.group(2).lower()
    try:
        c_base = TYPE_MAP[(category, kind)]
    except KeyError as exc:
        raise ValueError(f"unsupported interoperable type in: {statement}") from exc
    attributes = match.group("attributes").lower()
    value = re.search(r"(?:^|,)\s*value\s*(?:,|$)", attributes) is not None
    dimension_attribute = re.search(r"(?:^|,)\s*dimension\s*\(", attributes) is not None

    names: list[str] = []
    any_array = dimension_attribute
    for entity in _split_entities(match.group("entities")):
        entity_match = re.match(r"^([a-z][a-z0-9_]*)(\s*\(.*\))?$", entity, re.IGNORECASE)
        if entity_match is None:
            raise ValueError(f"unsupported declaration entity {entity!r} in: {statement}")
        names.append(entity_match.group(1))
        any_array = any_array or entity_match.group(2) is not None

    # No declaration in the bridge mixes scalar and array entities.  Reject one
    # if introduced so the generator cannot silently assign a wrong ABI.
    entity_array_flags = ["(" in entity for entity in _split_entities(match.group("entities"))]
    if len(set(entity_array_flags)) > 1 and not dimension_attribute:
        raise ValueError(f"mixed scalar/array declaration is unsupported: {statement}")
    return Declaration(c_base=c_base, value=value, array=any_array), names


def parse_bindings(source: str) -> list[Binding]:
    statements = logical_lines(source)
    try:
        interface_start = next(i for i, line in enumerate(statements) if line.lower() == "interface")
        interface_end = next(
            i for i, line in enumerate(statements[interface_start + 1 :], interface_start + 1)
            if line.lower() == "end interface"
        )
    except StopIteration as exc:
        raise ValueError("HFBTHO_GPU interface block not found") from exc

    bindings: list[Binding] = []
    index = interface_start + 1
    header_pattern = re.compile(
        r"^(?:(?P<prefix>(?:integer|real|logical|character|type)\s*\([^)]*\))\s+)?"
        r"(?P<procedure>subroutine|function)\s+(?P<local>[a-z][a-z0-9_]*)\s*"
        r"\((?P<arguments>[^)]*)\)(?P<suffix>.*)$",
        re.IGNORECASE,
    )
    while index < interface_end:
        header = header_pattern.match(statements[index])
        if header is None:
            index += 1
            continue
        bind_match = re.search(
            r"bind\s*\(\s*c\s*,\s*name\s*=\s*['\"]([^'\"]+)['\"]\s*\)",
            header.group("suffix"),
            re.IGNORECASE,
        )
        if bind_match is None:
            index += 1
            continue

        procedure_kind = header.group("procedure").lower()
        local_name = header.group("local")
        arguments = [item.strip() for item in header.group("arguments").split(",") if item.strip()]
        result_match = re.search(r"result\s*\(\s*([a-z][a-z0-9_]*)\s*\)", header.group("suffix"), re.IGNORECASE)
        result_name = result_match.group(1) if result_match else local_name

        declarations: dict[str, Declaration] = {}
        index += 1
        end_pattern = re.compile(rf"^end\s+{procedure_kind}(?:\s+{re.escape(local_name)})?$", re.IGNORECASE)
        while index < interface_end and end_pattern.match(statements[index]) is None:
            parsed = _parse_declaration(statements[index])
            if parsed is not None:
                declaration, names = parsed
                for name in names:
                    key = name.lower()
                    if key in declarations:
                        raise ValueError(f"duplicate declaration for {name} in {local_name}")
                    declarations[key] = declaration
            index += 1
        if index >= interface_end:
            raise ValueError(f"missing end statement for {local_name}")

        c_arguments: list[tuple[str, str]] = []
        for argument in arguments:
            declaration = declarations.get(argument.lower())
            if declaration is None:
                raise ValueError(f"argument {argument} of {local_name} has no interoperable declaration")
            c_arguments.append((declaration.parameter_type(), argument))

        if procedure_kind == "subroutine":
            return_type = "void"
        elif header.group("prefix") is not None:
            prefix_declaration = _parse_declaration(f"{header.group('prefix')} :: result")
            assert prefix_declaration is not None
            return_type = prefix_declaration[0].c_base
        else:
            result_declaration = declarations.get(result_name.lower())
            if result_declaration is None:
                raise ValueError(f"result {result_name} of {local_name} has no interoperable declaration")
            return_type = result_declaration.c_base

        bindings.append(
            Binding(
                name=bind_match.group(1),
                return_type=return_type,
                arguments=tuple(c_arguments),
            )
        )
        index += 1

    names = [binding.name for binding in bindings]
    duplicates = sorted({name for name in names if names.count(name) > 1})
    if duplicates:
        raise ValueError(f"duplicate BIND(C) names: {', '.join(duplicates)}")
    if not bindings:
        raise ValueError("HFBTHO GPU interface contains no BIND(C) procedures")
    return bindings


def render(bindings: list[Binding], source_path: Path) -> str:
    lines = [
        f"/* Generated from {source_path.name}'s Fortran BIND(C) interface by",
        "   tools/generate_hfbtho_gpu_abi.py.  Do not edit by hand. */",
        "",
    ]
    for binding in bindings:
        if binding.arguments:
            parameters = ", ".join(f"{c_type}{name}" if c_type.endswith(" *") else f"{c_type} {name}" for c_type, name in binding.arguments)
            unused = ", ".join(f"(void){name}" for _, name in binding.arguments)
        else:
            parameters = "void"
            unused = "(void)0"
        lines.extend(
            [
                f"HFBTHO_GPU_ABI({binding.return_type}, {binding.name},",
                f"               ({parameters}),",
                f"               ({unused}))",
            ]
        )
    return "\n".join(lines) + "\n"


def atomic_write(path: Path, payload: str) -> None:
    try:
        if path.read_text(encoding="utf-8") == payload:
            return
    except FileNotFoundError:
        pass

    temporary_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=path.parent,
            prefix=f".{path.name}.",
            delete=False,
        ) as handle:
            temporary_path = Path(handle.name)
            os.fchmod(handle.fileno(), 0o644)
            handle.write(payload)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary_path, path)
        temporary_path = None
    finally:
        if temporary_path is not None:
            temporary_path.unlink(missing_ok=True)


def main(argv: list[str] | None = None) -> int:
    repository = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--source",
        type=Path,
        default=repository / "code" / "src" / "hfbtho_gpu_bridge.f90",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=repository / "code" / "src" / "hfbtho_gpu_abi.inc",
    )
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args(argv)

    try:
        rendered = render(parse_bindings(args.source.read_text(encoding="utf-8")), args.source)
    except (OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    if args.check:
        try:
            current = args.output.read_text(encoding="utf-8")
        except OSError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 1
        if current != rendered:
            sys.stderr.writelines(
                difflib.unified_diff(
                    current.splitlines(keepends=True),
                    rendered.splitlines(keepends=True),
                    fromfile=str(args.output),
                    tofile="generated",
                )
            )
            return 1
        return 0

    try:
        atomic_write(args.output, rendered)
    except OSError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
