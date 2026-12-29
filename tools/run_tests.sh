#!/bin/sh
# Run the unit tests headless. Exit code = number of failed checks (0 = pass).
# GODOT can point at your Godot 4.8 executable; otherwise it is looked up.
GD="${GODOT:-$(command -v godot || echo godot)}"
cd "$(dirname "$0")/.." && "$GD" --headless --path . -s res://tests/run_tests.gd -- --nosteam
