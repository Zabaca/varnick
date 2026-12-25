#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["vncdotool==2.0.0"]
# ///
"""Runs a scenario other than the smoke one, as `bed.py smoke` runs that: the same fresh machine, report and exit status.

    uv run scripts/bed/scenario.py <name> [--app <path>]     <name> is a module beside this one: first_run_claude, first_run_terminal, dark_panes, quick_exit, ended_working, lost_prompt, clear_long, full_disk, restarts, board_marks, big_paste, close_focus, controlled_card, hung_page, paired_exit, typed_after_end, address_bar_kept
"""

import argparse
import importlib
import signal
import sys

sys.dont_write_bytecode = True  # no __pycache__ beside the scripts
import bed  # noqa: E402


def interrupt(*_):
    raise KeyboardInterrupt


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("name")
    parser.add_argument("--app", default=str(bed.ROOT / ".build" / "app" / "Varnick.app"))
    args = parser.parse_args()
    # A TERM or a hangup unwinds as ^C does, so the machine is deleted.
    for number in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, interrupt)
    # The scenario imports what it shares with the smoke one before its module takes that name, which `bed.smoke` imports.
    sys.modules["smoke"] = importlib.import_module(args.name)
    try:
        return bed.smoke(args)
    except bed.BedError as error:  # what `bed.py`'s own `main` answers: an app that isn't there says nothing about the build
        print(f"error: bed: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
