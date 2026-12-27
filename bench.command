#!/bin/bash
# Замер двойным щелчком на Mac, то же, что make bench
cd "$(dirname "$0")" && exec python3 run.py bench "$@"
