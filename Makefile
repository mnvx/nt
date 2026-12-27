# Команды одни и те же на Mac, Linux и Windows. Что делать на каждой системе, решает run.py.
#   make install   скачать движок и собрать карту, что уже готово, пропускается
#   make start     запустить игру
#   make map       пересобрать карту, например после правок в data/corrections
#   make bench     замерить скорость, около двух с половиной минут
# Для другого города допиши его имя: make install-chekhov, make start-chekhov
# Новый город из любого места мира: make city NAME=difc PLACE="Dubai, DIFC district", потом make start-difc

CITY := moscow
PYTHON := $(if $(filter Windows_NT,$(OS)),python,python3)
CITIES := $(filter-out moscow,$(basename $(notdir $(wildcard game/cities/*.json))))
COMMANDS := start install map bench

.PHONY: city $(COMMANDS) $(foreach c,$(CITIES),$(addsuffix -$(c),$(COMMANDS)))

export NAME PLACE KM
city:
	@$(PYTHON) run.py city

$(COMMANDS):
	@$(PYTHON) run.py $@ --city $(CITY)

define city_rules
$(addsuffix -$(1),$(COMMANDS)): %-$(1):
	@$$(PYTHON) run.py $$* --city $(1)
endef
$(foreach c,$(CITIES),$(eval $(call city_rules,$(c))))
