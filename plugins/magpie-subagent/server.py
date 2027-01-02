import json, sys
from pathlib import Path
for _s in (sys.stdin, sys.stdout, sys.stderr):
    try: _s.reconfigure(encoding="utf-8")
    except Exception: pass
sys.path.insert(0, str(Path(__file__).parent))
from cp_tools_meta import MCP_TOOLS, SERVER_NAME, SERVER_VERSION
from cp_runner import MagpieRuntime

RT = MagpieRuntime()

def _norm(r):
    return (str(r[0]), r[1]) if isinstance(r, tuple) and len(r) == 2 else (str(r), None)
def _call(fn, a):
    try: return fn(**a)
    except TypeError: return fn(*a.values())
def _text(s=None):
    s = RT.tier_store.load() if s is None else s
    return str(s) if not isinstance(s, dict) else "%s v%s | backend=%s | max_concurrent=%s | tiers=%s" % (SERVER_NAME, SERVER_VERSION, s.get("default_backend", "opencode"), s.get("max_concurrent"), json.dumps(s.get("tiers"), ensure_ascii=False))
def _save(tiers, mc, backend=None):
    kw = {k: v for k, v in (("tiers", tiers), ("max_concurrent", mc), ("default_backend", backend)) if v is not None}
    if kw:
        RT.tier_store.save(**kw)

def dispatch_tool(name, args):
    a = args or {}
    if name == "magpie_list_models":
        d = RT.fetch_models(refresh=bool(a.get("refresh")))
        items = d.get("models", []) if isinstance(d, dict) else d
        items = items if isinstance(items, list) else [items]
        q = str(a.get("query") or "").strip().lower()
        rows = [m for m in items if not q or q in json.dumps(m, ensure_ascii=False).lower()]
        return ("\n".join(m if isinstance(m, str) else json.dumps(m, ensure_ascii=False) for m in rows) or "(no models)", None)
    if name == "magpie_tier":
        act = str(a.get("action") or "get").lower()
        if act == "set":
            tiers = a.get("tiers")
            if tiers is None and a.get("tier"):
                tiers = {str(a.get("tier")): str(a.get("model") or "")}
            _save(tiers, a.get("max_concurrent"), a.get("default_backend"))
        elif act == "clear":
            if a.get("tier"):
                _save({str(a.get("tier")): ""}, None)
            else:
                _save({"deep": "", "standard": "", "fast": ""}, None)
        cfg = RT.tier_store.load()
        return (_text(cfg), cfg)
    if name == "magpie_ledger":
        RT.ledger.reconcile_window_tasks()
        rows = RT.ledger.read_entries(limit=int(a.get("limit") or 20), status_filter=a.get("status_filter")) or []
        return ("\n".join(json.dumps(e, ensure_ascii=False) for e in rows) or "(empty)", None)
    if name == "magpie_ask": return _norm(_call(RT.ask, a))
    if name == "magpie_launch_window":
        kw = {
            k: a[k]
            for k in (
                "task", "workspace", "cli", "tier", "model", "effort", "title",
                "agent", "write_scopes", "lane_id", "depends_on", "allow_subdispatch",
            )
            if k in a
        }
        return _norm(RT.launch_window(**kw))
    if name == "magpie_status": return _norm(_call(RT.status, a))
    raise ValueError("unknown tool: %s" % name)

def handle(msg):
    mid, m, p = msg.get("id"), msg.get("method"), msg.get("params") or {}
    res, err = None, None
    if m == "initialize":
        res = {"protocolVersion": p.get("protocolVersion", "2024-11-05"), "capabilities": {"tools": {}}, "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION}}
    elif m == "ping": res = {}
    elif m == "tools/list": res = {"tools": MCP_TOOLS}
    elif m == "tools/call":
        try:
            text, struct = dispatch_tool(p.get("name", ""), p.get("arguments") or {})
            res = {"content": [{"type": "text", "text": text}], "isError": False}
            if struct is not None: res["structuredContent"] = struct
        except Exception as e:
            res = {"content": [{"type": "text", "text": "error: %s" % e}], "isError": True}
    elif mid is not None:
        err = {"code": -32601, "message": "method not found: %s" % m}
    if mid is None: return None
    return {"jsonrpc": "2.0", "id": mid, "error": err} if err else {"jsonrpc": "2.0", "id": mid, "result": res}

def main():
    for line in sys.stdin:
        line = line.strip()
        if not line: continue
        try: msg = json.loads(line)
        except Exception: continue
        out = handle(msg) if isinstance(msg, dict) else None
        if out: sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n"); sys.stdout.flush()

if __name__ == "__main__": main()
