.PHONY: start install map bench

GODOT := Godot_v4.8-stable_macos.arm64.zip
GODOT_URL := https://github.com/godotengine/godot/releases/download/4.8-stable/$(GODOT)
GODOT_SHA := 3df1db4f3b3ecfaf9d759166e3129881a3cf88e3c2ad9190cbd6d7831c42826aa13aa468e71d83c27368c6fabd0f5689b6902ce3ce350e60a04ac081ae8991b5
PY := .venv/bin/python
# Сборка карты пишет этот файл последним: если он есть, карта готова
MAP := game/data/tiles/horizon.far

# Запустить игру
start:
	@test -f $(MAP) || { echo "Сначала выполни: make install"; exit 1; }
	@./play.command

# Скачать движок и собрать карту. Что уже готово, пропускается
install: engine/$(GODOT) $(MAP)
	@echo "Готово. Запуск: make start"

engine/$(GODOT):
	@echo "Скачиваю Godot, 66 МБ..."
	@curl -fL --retry 3 -o $@.part $(GODOT_URL)
	@echo "$(GODOT_SHA)  $@.part" | shasum -a 512 -c - >/dev/null || { rm -f $@.part; echo "Архив Godot повреждён, попробуй ещё раз"; exit 1; }
	@mv $@.part $@

$(MAP):
	@$(MAKE) --no-print-directory map

# Пересобрать карту, например после правок в data/corrections.json
map: .venv/ready
	@mkdir -p data/cache
	@echo "Скачиваю данные карты..."
	@$(PY) proto/fetch.py
	@echo "Собираю карту, несколько минут..."
	@$(PY) -W ignore proto/world.py

.venv/ready: proto/requirements.txt
	@python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))' || { echo "Нужен Python 3.10 или новее: brew install python"; exit 1; }
	@python3 -m venv .venv
	@$(PY) -m pip install -q -r proto/requirements.txt
	@touch $@

# Замерить скорость на Mac, около двух с половиной минут
bench:
	@./bench.command
