#!/usr/bin/env python3
"""V26AU exact build label; scanner untouched."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/"krokiet/ui/main_window.slint"
s=p.read_text(encoding="utf-8")
a='text: "26AT\\nKrokiet\\n12.0.2";'
b='text: "26AU\\nKrokiet\\n12.0.2";'
if s.count(a)!=1:sys.exit("V26AU_ABORT: build label expected once")
p.write_text(s.replace(a,b,1),encoding="utf-8")
