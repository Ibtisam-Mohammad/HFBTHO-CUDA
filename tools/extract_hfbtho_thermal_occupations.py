#!/usr/bin/env python3
"""Extract and compare HFBTHO finite-temperature occupation records.

HFBTHO writes thermal restart data in unformatted sequential records.  The
thermal block starts at the ``Temperat`` marker and is followed by:

* temperature and the three entropy components,
* ``nuv`` and ``nqp``,
* proton finite-temperature occupations ``fp_T``,
* neutron finite-temperature occupations ``fn_T``.
"""

from __future__ import annotations

import argparse
import math
import struct
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class ThermalRecord:
    path: Path
    temperature: float
    entropy: tuple[float, float, float]
    nuv: int
    nqp: int
    fp_t: tuple[float, ...]
    fn_t: tuple[float, ...]


def read_records(path: Path) -> list[bytes]:
    data = path.read_bytes()
    records: list[bytes] = []
    pos = 0
    while pos + 8 <= len(data):
        (size,) = struct.unpack("<i", data[pos : pos + 4])
        if size < 0 or pos + size + 8 > len(data):
            raise ValueError(f"{path}: invalid record length {size} at byte {pos}")
        body = data[pos + 4 : pos + 4 + size]
        (tail_size,) = struct.unpack("<i", data[pos + 4 + size : pos + 8 + size])
        if tail_size != size:
            raise ValueError(f"{path}: mismatched record marker at byte {pos}: {size} != {tail_size}")
        records.append(body)
        pos += size + 8
    if pos != len(data):
        raise ValueError(f"{path}: trailing {len(data) - pos} bytes after final record")
    return records


def unpack_doubles(path: Path, record: bytes, count: int, label: str) -> tuple[float, ...]:
    expected = count * 8
    if len(record) != expected:
        raise ValueError(f"{path}: {label} record has {len(record)} bytes, expected {expected}")
    return struct.unpack("<" + "d" * count, record)


def extract_thermal(path: Path) -> ThermalRecord:
    records = read_records(path)
    try:
        idx = records.index(b"Temperat")
    except ValueError as exc:
        raise ValueError(f"{path}: missing Temperat thermal marker") from exc
    if idx + 4 >= len(records):
        raise ValueError(f"{path}: incomplete thermal block after Temperat marker")

    temperature, entropy_n, entropy_p, entropy_total = unpack_doubles(
        path, records[idx + 1], 4, "temperature/entropy"
    )
    if len(records[idx + 2]) != 8:
        raise ValueError(f"{path}: nuv/nqp record has {len(records[idx + 2])} bytes, expected 8")
    nuv, nqp = struct.unpack("<ii", records[idx + 2])
    if nqp <= 0:
        raise ValueError(f"{path}: invalid nqp {nqp}")
    fp_t = unpack_doubles(path, records[idx + 3], nqp, "fp_T")
    fn_t = unpack_doubles(path, records[idx + 4], nqp, "fn_T")
    return ThermalRecord(
        path=path,
        temperature=temperature,
        entropy=(entropy_n, entropy_p, entropy_total),
        nuv=nuv,
        nqp=nqp,
        fp_t=fp_t,
        fn_t=fn_t,
    )


def read_summary(path: Path) -> dict[str, str]:
    fields: dict[str, str] = {}
    for line in path.read_text().splitlines():
        if not line.strip():
            continue
        key, _, value = line.partition("\t")
        fields[key] = value
    return fields


def max_abs_delta(a: tuple[float, ...], b: tuple[float, ...]) -> float:
    if len(a) != len(b):
        raise ValueError(f"vector length mismatch: {len(a)} != {len(b)}")
    return max((abs(x - y) for x, y in zip(a, b)), default=0.0)


def sum_abs_delta(a: tuple[float, ...], b: tuple[float, ...]) -> float:
    if len(a) != len(b):
        raise ValueError(f"vector length mismatch: {len(a)} != {len(b)}")
    return math.fsum(abs(x - y) for x, y in zip(a, b))


def vector_sum(values: tuple[float, ...]) -> float:
    return math.fsum(values)


def parse_pair(value: str) -> tuple[str, Path, Path, Path, Path]:
    label, sep, rest = value.partition("=")
    if not sep or not label:
        raise argparse.ArgumentTypeError("--pair must be label=cpu_hel,gpu_hel,cpu_summary,gpu_summary")
    parts = rest.split(",")
    if len(parts) != 4:
        raise argparse.ArgumentTypeError("--pair must provide exactly four comma-separated paths")
    return label, *(Path(part) for part in parts)  # type: ignore[return-value]


def format_float(value: float) -> str:
    return f"{value:.12g}"


def run_pair(label: str, cpu_hel: Path, gpu_hel: Path, cpu_summary: Path, gpu_summary: Path) -> list[str]:
    cpu = extract_thermal(cpu_hel)
    gpu = extract_thermal(gpu_hel)
    cpu_fields = read_summary(cpu_summary)
    gpu_fields = read_summary(gpu_summary)
    cpu_energy = float(cpu_fields["current_energy"])
    gpu_energy = float(gpu_fields["current_energy"])
    cpu_free = cpu_energy - cpu.temperature * cpu.entropy[2]
    gpu_free = gpu_energy - gpu.temperature * gpu.entropy[2]
    if cpu.nqp != gpu.nqp or cpu.nuv != gpu.nuv:
        raise ValueError(f"{label}: CPU/GPU nqp/nuv mismatch: {cpu.nuv}/{cpu.nqp} vs {gpu.nuv}/{gpu.nqp}")

    rows = [
        "\t".join(
            [
                "case",
                "temperature_cpu",
                "temperature_gpu",
                "entropy_total_cpu",
                "entropy_total_gpu",
                "max_abs_entropy_delta",
                "nuv",
                "nqp",
                "max_abs_fp_T_delta",
                "max_abs_fn_T_delta",
                "sum_abs_fp_T_delta",
                "sum_abs_fn_T_delta",
                "sum_fp_T_cpu",
                "sum_fp_T_gpu",
                "sum_fn_T_cpu",
                "sum_fn_T_gpu",
                "free_energy_e_minus_t_s_cpu",
                "free_energy_e_minus_t_s_gpu",
                "free_energy_delta",
            ]
        )
    ]
    rows.append(
        "\t".join(
            [
                label,
                format_float(cpu.temperature),
                format_float(gpu.temperature),
                format_float(cpu.entropy[2]),
                format_float(gpu.entropy[2]),
                format_float(max_abs_delta(cpu.entropy, gpu.entropy)),
                str(cpu.nuv),
                str(cpu.nqp),
                format_float(max_abs_delta(cpu.fp_t, gpu.fp_t)),
                format_float(max_abs_delta(cpu.fn_t, gpu.fn_t)),
                format_float(sum_abs_delta(cpu.fp_t, gpu.fp_t)),
                format_float(sum_abs_delta(cpu.fn_t, gpu.fn_t)),
                format_float(vector_sum(cpu.fp_t)),
                format_float(vector_sum(gpu.fp_t)),
                format_float(vector_sum(cpu.fn_t)),
                format_float(vector_sum(gpu.fn_t)),
                format_float(cpu_free),
                format_float(gpu_free),
                format_float(abs(cpu_free - gpu_free)),
            ]
        )
    )
    return rows


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--pair",
        action="append",
        type=parse_pair,
        required=True,
        metavar="LABEL=CPU_HEL,GPU_HEL,CPU_SUMMARY,GPU_SUMMARY",
        help="Compare one CPU/GPU thermal pair.",
    )
    args = parser.parse_args()

    first = True
    for label, cpu_hel, gpu_hel, cpu_summary, gpu_summary in args.pair:
        rows = run_pair(label, cpu_hel, gpu_hel, cpu_summary, gpu_summary)
        if first:
            print(rows[0])
            first = False
        print(rows[1])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
