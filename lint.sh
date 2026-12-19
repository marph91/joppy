#!/bin/sh

uv run ruff check  # ruff first, because it's fastest
uv run mypy .
