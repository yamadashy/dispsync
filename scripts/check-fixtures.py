#!/usr/bin/env python3
"""Works out every answer in fixtures/ again, with exact fractions and from the DDC/CI layout.

It uses neither the Swift nor the Lyren code, so the tables do not depend on what one of them
says. The rules are in fixtures/README.md. Usage: scripts/check-fixtures.py
"""
import csv
import sys
from fractions import Fraction
from functools import reduce
from math import floor
from pathlib import Path

folder = Path(__file__).resolve().parent.parent / "fixtures"
wrong = 0


def rows(name, header):
    with open(folder / name, newline="") as file:
        table = csv.reader(file, delimiter="\t", quoting=csv.QUOTE_NONE)
        assert next(table) == header, f"{name}: other columns"
        found = list(table)
    assert found, f"{name}: no rows"
    for line, row in enumerate(found, 2):
        assert len(row) == len(header), f"{name}:{line}: {len(row)} cells"
        yield f"{name}:{line}", row
    print(f"{name}: {len(found)} rows")


def check(place, found, wanted):
    global wrong
    if found != wanted:
        wrong += 1
        print(f"{place}: the table has {found}, but it is {wanted}")


def half_up(x):
    return floor(x + Fraction(1, 2))


def is_tie(x):
    return x - floor(x) == Fraction(1, 2)


def mapping():
    header = ["level", "headroom", "bright", "dark", "percent", "nits", "differs", "note"]
    for place, (level, headroom, bright, dark, percent, nits, differs, _) in rows("mapping.tsv", header):
        bright = min(max(Fraction(bright), -70), 100)
        dark = min(max(Fraction(dark), -200), 25)
        white = Fraction(int(level), 65536) / max(Fraction(int(headroom), 2**23), 1)
        exact = dark + (100 + bright - dark) * white / 400
        check(place, percent, str(min(max(half_up(exact), 0), 100)))
        tenths = half_up(white * 10)
        check(place, nits, f"{tenths // 10}.{tenths % 10}")
        # A difference is only allowed for the reason that the README gives.
        if differs != "-":
            who, what, value = differs.split(" ")
            if (who, what) == ("swift", "percent"):
                known = is_tie(exact) and int(value) == int(percent) - 1
            elif (who, what) == ("swift", "nits"):
                known = is_tie(white * 10) and Fraction(value) * 10 == tenths - 1
            elif (who, what) == ("lyren", "percent"):
                near = abs(exact - floor(exact) - Fraction(1, 2)) < Fraction(2, 10**6)
                known = near and abs(int(value) - int(percent)) == 1
            else:
                known = False
            check(place, f"{differs}: {known}", f"{differs}: True")


def checksum(start, data):
    return reduce(lambda a, b: a ^ b, data, start)


def answer(reply):
    data = bytes.fromhex(reply)
    if len(data) < 11 or data[0] != 0x6E or data[1] not in (0x88, 0x51) or data[2] != 2 or data[4] != 0x10:
        return "invalid"
    # Over the host's address 50 and the real length 88, whichever of the two was sent.
    if checksum(0x50 ^ 0x6E ^ 0x88, data[2:10]) != data[10]:
        return "invalid"
    most, now = int.from_bytes(data[6:8], "big"), int.from_bytes(data[8:10], "big")
    if data[3] == 1:
        return "unsupported"
    return f"{now} {most}" if data[3] == 0 and most > 0 else "invalid"


def ddc():
    for place, (reply, wanted, _) in rows("ddc-replies.tsv", ["reply", "answer", "note"]):
        check(place, wanted, answer(reply))
    for place, (reply, value, request, _) in rows("ddc-requests.tsv", ["reply", "value", "request", "note"]):
        data = None
        if reply == "-":
            data = bytes([0x82, 0x01, 0x10])
        elif answer(reply) not in ("invalid", "unsupported") and max(
            int(value), int(answer(reply).split()[0])
        ) <= int(answer(reply).split()[1]):
            data = bytes([0x84, 0x03, 0x10]) + int(value).to_bytes(2, "big")
        check(place, request, "none" if data is None else (data + bytes([checksum(0x6E ^ 0x51, data)])).hex())


mapping()
ddc()
sys.exit(1 if wrong else 0)
