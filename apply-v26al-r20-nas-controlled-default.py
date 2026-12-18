#!/usr/bin/env python3
"""R20 scoped Synology controlled-default release label.

R20 intentionally changes NO duplicate engine or default scan behaviour.
Verified Synology opt-in occurs exclusively through R20-Launch.cmd.
"""
from pathlib import Path
import sys
if len(sys.argv)!=2:sys.exit("Usage: python apply-v26al-r20-nas-controlled-default.py czkawka")
root=Path(sys.argv[1])
replacements=[
    "krokiet/ui/main_window.slint",
    "krokiet/ui/screens/about.slint",
    "krokiet/ui/popups/popup_search_method_r2.slint"
]
changes=[]
for path in replacements:
    file=root/path
    s=file.read_text(encoding="utf-8")
    old="Build v2.6AL-R19-NAS"
    if s.count(old)!=1:sys.exit("R20_ABORT unexpected GUI label in "+path)
    changes.append((file,s.replace(old,"Build v2.6AL-R20-NAS",1)))
for file,s in changes:file.write_text(s,encoding="utf-8")
print("R20_SCOPED_LAUNCHER_ONLY production scan engine unchanged; build label advanced")
