#!/bin/bash
# Замер на Mac, около двух с половиной минут. Клавиатуру и мышь не трогать.
cd "$(dirname "$0")" || exit 1
./play.command --bench "$@"
cat game/bench.log
