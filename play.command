#!/bin/bash
# Запуск игры на Mac: распаковывает Godot в папку проекта, готовит текстуры и открывает игру.
cd "$(dirname "$0")" || exit 1
G="engine/Godot.app/Contents/MacOS/Godot"
if [ ! -x "$G" ]; then
  echo "Распаковываю Godot..."
  ditto -xk engine/Godot_v4.8-stable_macos.arm64.zip engine || { echo "Не распаковалось"; exit 1; }
fi
# Подготовка нужна в первый раз и после любых изменений в коде, моделях или текстурах.
if [ ! -f game/.godot/ready ] || [ -n "$(find game -path game/.godot -prune -o -path game/data -prune -o -type f ! -name '*.log' ! -name '*.import' ! -name '*.uid' -newer game/.godot/ready -print | head -1)" ]; then
  echo "Готовлю файлы, около минуты..."
  "$G" --headless --path game --import > game/import.log 2>&1 && touch game/.godot/ready
fi
echo "Запускаю. Первые секунды может подтормаживать."
"$G" --path game -- "$@" > game/run.log 2>&1
