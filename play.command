#!/bin/bash
# Запуск двойным щелчком на Mac, то же, что make start
cd "$(dirname "$0")" && exec python3 run.py start "$@"
