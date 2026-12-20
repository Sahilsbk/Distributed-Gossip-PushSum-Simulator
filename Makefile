ERLC ?= erlc
SOURCES := $(wildcard src/*.erl)
BEAMS := $(patsubst src/%.erl,ebin/%.beam,$(SOURCES))

.PHONY: all test benchmark benchmark-failures plots clean
all: $(BEAMS)

ebin/%.beam: src/%.erl
	mkdir -p ebin
	$(ERLC) -Wall -o ebin $<

test: all
	python3 tests/test_simulator.py

benchmark: all
	python3 scripts/benchmark.py --mode baseline

benchmark-failures: all
	python3 scripts/benchmark.py --mode failures

plots:
	python3 scripts/plot_results.py

clean:
	rm -rf ebin
