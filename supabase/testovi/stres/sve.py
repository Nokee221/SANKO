"""Pokreće sve stres scenarije redom i javlja zbirni rezultat.

    python supabase/testovi/stres/sve.py
"""
import subprocess, sys, os
from pathlib import Path

HERE = Path(__file__).resolve().parent
env = {**os.environ, "PYTHONUTF8": "1", "PYTHONIOENCODING": "utf-8"}
failed = []
for s in sorted(HERE.glob("s[0-9]_*.py")):
    print(f"\n######## {s.name}", flush=True)
    r = subprocess.run([sys.executable, str(s)], cwd=HERE, env=env)
    if r.returncode != 0:
        failed.append(s.name)
print("\n" + ("SVE U REDU." if not failed else "PADAJU: " + ", ".join(failed)))
sys.exit(1 if failed else 0)
