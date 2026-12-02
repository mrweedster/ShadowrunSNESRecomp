"""Witness hook: count the constant-Z fold's decisions during a regeneration.

Put this file's directory on PYTHONPATH and the generator's every import of
v2.decoder goes through a loader proxy that wraps one function,
_apply_constant_z_fold -- the pass that rewrites a statically proven BEQ/BNE into
an unconditional goto -- and remembers every decode graph it builds. At exit it
prints one line to stderr:

    foldprobe: fold_calls=N fold_applied=N graph_fold_records=N fields={...}

which is how tests/fold_charge_census.sh answers "does the fold ever fire on this
ROM, and does it ever prove a taken direction?" instead of asserting it.

It changes no generator behaviour and prints nothing on stdout, because
regen.sh captures a tool's stdout as data; a stray line there corrupts the run.
"""
import atexit
import sys
import weakref

REGISTRY = []
STATS = {"calls": 0, "returned_true": 0}


def _shape(vals):
    import collections

    counts = collections.Counter(repr(value) for value in vals)
    return dict(counts) if len(counts) <= 8 else f"{len(counts)} distinct"


def _report():
    folds = []
    for ref in REGISTRY:
        graph = ref()
        if graph is None:
            continue
        folds.extend(getattr(graph, "const_z_folds", []) or [])
    fields = {}
    for fold in folds:
        items = list(fold.items()) if isinstance(fold, dict) else [
            (name, getattr(fold, name, None)) for name in dir(fold) if not name.startswith("_")
        ]
        for key, value in items:
            name = str(key)
            if "fold" in name or name in ("taken", "unconditional", "direction", "kind", "opcode"):
                fields.setdefault(name, []).append(value)
    print(
        f"foldprobe: fold_calls={STATS['calls']} fold_applied={STATS['returned_true']} "
        f"graph_fold_records={len(folds)} "
        f"fields={ {k: _shape(v) for k, v in sorted(fields.items())} }",
        file=sys.stderr,
        flush=True,
    )


def _patch(module):
    try:
        original = module._apply_constant_z_fold
    except AttributeError:
        return

    def counted(graph, *args, **kwargs):
        STATS["calls"] += 1
        result = original(graph, *args, **kwargs)
        if result:
            STATS["returned_true"] += 1
        return result

    module._apply_constant_z_fold = counted

    original_init = module.FunctionDecodeGraph.__init__

    def patched_init(self, *args, **kwargs):
        original_init(self, *args, **kwargs)
        REGISTRY.append(weakref.ref(self))

    module.FunctionDecodeGraph.__init__ = patched_init
    atexit.register(_report)


class _LoaderProxy:
    def __init__(self, loader):
        self._loader = loader

    def create_module(self, spec):
        return self._loader.create_module(spec)

    def exec_module(self, module):
        self._loader.exec_module(module)
        try:
            _patch(module)
        except Exception as exc:  # noqa: BLE001 - the witness must not break a build
            print(f"foldprobe: patch failed {type(exc).__name__}: {exc}", file=sys.stderr, flush=True)

    def __getattr__(self, name):
        return getattr(self._loader, name)


class _Finder:
    def find_spec(self, fullname, path=None, target=None):
        if fullname != "v2.decoder":
            return None
        sys.meta_path.remove(self)
        try:
            from importlib.machinery import PathFinder

            spec = PathFinder.find_spec(fullname, path, target)
        finally:
            sys.meta_path.insert(0, self)
        if spec is not None and spec.loader is not None:
            spec.loader = _LoaderProxy(spec.loader)
        return spec


sys.meta_path.insert(0, _Finder())
