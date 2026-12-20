#!/usr/bin/env python3
"""Build entry point for CSQTTR, including MainTheme packaging for Android."""
import runpy
from pathlib import Path
runpy.run_path(str(Path(__file__).with_name("build.py")), run_name="__main__")
