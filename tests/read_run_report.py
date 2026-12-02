#!/usr/bin/env python3
"""Extract the Windows run report fields quoted in evidence/artifacts/windows_run_20261122.md."""
import json, sys

d = json.load(open(sys.argv[1]))
b = d["build"]
o = d["os"]
s = d["sdl"]
bc = d["breadcrumbs"]
ex = d["execution_share"]
st = d["status"]
ab = d["unresolved_abandons"]

print("reason = %s   timestamp = %s   seh = %r" % (d["reason"], d["timestamp"], d["seh"]))
print("build  = %s" % json.dumps(b, sort_keys=True))
print("os     = %s" % json.dumps(o, sort_keys=True))
print("sdl    = %s" % json.dumps(s, sort_keys=True))
print("status = %s" % json.dumps(st, sort_keys=True))
print("unresolved_abandons = %s" % json.dumps(
    {k: ab[k] for k in ("total_hits", "distinct_sites", "overflowed_hits")}, sort_keys=True))
print("execution_share = %s" % json.dumps(ex, sort_keys=True))
print("stack_balance = %s   stack_balance_disabled = %s   recomp_stack.top = %s" % (
    json.dumps(d["stack_balance"]), d["stack_balance_disabled"], d["recomp_stack"]["top"]))
print("ppu_frames.disabled = %s   wram_probes.disabled = %s   dispatch_log.disabled = %s" % (
    d["ppu_frames"]["disabled"], d["wram_probes"]["disabled"], d["dispatch_log"]["disabled"]))
print("modules listed = %d;  the ones that are not under C:\\Windows:" % len(d["modules"]))
for m in d["modules"]:
    if "WINDOWS\\" not in m["path"].upper():
        print("   image_size=%-10d %s" % (m["size"], m["path"]))
print()
print("breadcrumb ring: write_idx=%d events=%d" % (bc["write_idx"], len(bc["events"])))
for e in bc["events"]:
    print("   t_ms=%5d  %s" % (e["t_ms"], e["msg"]))
