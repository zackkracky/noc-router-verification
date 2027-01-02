SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c
.DEFAULT_GOAL := help

# SIM: verilator | xcelium. No trailing comments on variable lines (make keeps the spaces).
SIM ?= verilator
TEST ?= tb_smoke
SEED ?= 1
WAVES ?= 0
LOGDIR := logs
LOG := $(LOGDIR)/$(TEST)_s$(SEED)_$(SIM).log
BUILD := obj_$(TEST)
XR_LIB := xcelium_$(TEST)

# tb/tests/$(TEST).f if present, else filelist.f; FILELIST= overrides
FILELIST ?= $(firstword $(wildcard tb/tests/$(TEST).f) filelist.f)
# '#' via a variable: GNU make <4.3 reads a bare # inside $(shell ...) as a comment (TP-003)
HASH := \#
SRCS := $(shell sed -e 's/$(HASH).*//' -e '/^[[:space:]]*$$/d' $(FILELIST) 2>/dev/null)

VL := verilator --timing --assert --timescale 1ns/1ps --top-module $(TEST) -f $(FILELIST) $(VLFLAGS)
XR := xrun -sv -timescale 1ns/1ps -top $(TEST) -f $(FILELIST) -svseed $(SEED) \
      -xmlibdirname $(XR_LIB) -nocopyright $(XRFLAGS)

XRFLAGS ?=
VLFLAGS  ?=

ifeq ($(WAVES),1)
ifeq ($(SIM),xcelium)
WAVE := $(LOGDIR)/$(TEST)_s$(SEED).vcd
XR += -access +r
else
WAVE := $(LOGDIR)/$(TEST)_s$(SEED).fst
VL_TRACE := --trace-fst
endif
PLUS := +dumpfile=$(WAVE)
endif

# make check: every tb/tests/*.f, lint once, sim per seed; summary in logs/summary.txt
TESTS ?= $(filter-out tb_fifo_bad_depth,$(sort $(basename $(notdir $(wildcard tb/tests/*.f)))))
SEEDS ?= 1

.PHONY: help check-sources lint lint-rtl build sim run seedcheck waves check neg regress mutate cov formal clean

help:
	@echo "make lint     TEST=tb_noc_pkg                Verilator -Wall, warnings fatal"
	@echo "make lint-rtl FILE=rtl/back/rr_arbiter.sv   one RTL file, no testbench"
	@echo "make build    TEST=tb_noc_pkg                compile only"
	@echo "make sim      TEST=tb_noc_pkg SEED=1         build + run, require TEST PASSED (run = alias)"
	@echo "make sim      TEST=tb_noc_pkg WAVES=1        also dump logs/<test>_s<seed>.fst"
	@echo "make waves    TEST=tb_noc_pkg SEED=1         open that dump in GTKWave"
	@echo "make sim      TEST=tb_noc_pkg SIM=xcelium    same test on xrun (VCD if WAVES=1)"
	@echo "make sim      TEST=tb_fifo_link XRFLAGS=+define+FLIT_IF_CLOCKING   extra tool flags (VLFLAGS= for verilator)"
	@echo "make check    SEEDS=\"1 2 3\"                lint + sim every tb/tests/*.f, summary in logs/summary.txt (CI runs this)"
	@echo "make neg                                  Verilator expected-fail framing and invalid-VC tests"
	@echo "make seedcheck SIM=xcelium                 +seed= and the simulator seed both reach the run (CI: verilator)"
	@echo "make regress  SEEDS=\"1 2 3\"                every tb/tests/*.f x seed, summary in logs/regress.log"
	@echo "make mutate   SEEDS=\"1 2 3\" JOBS=4          scripts/mutants/*.toml, report in logs/mutate/summary.md"
	@echo "make cov | formal                          Phase 2"
	@echo "make clean"

check-sources:
	@test -n "$(SRCS)" || { echo "FAIL: $(FILELIST) has no sources"; exit 1; }

lint: check-sources
ifeq ($(SIM),xcelium)
	@mkdir -p $(LOGDIR)
	$(XR) -elaborate -l $(LOGDIR)/$(TEST)_lint_xcelium.log
else
	@mkdir -p $(LOGDIR)
	$(VL) --lint-only -Wall 2>&1 | tee $(LOGDIR)/$(TEST)_lint_verilator.log
endif

build: check-sources
	@mkdir -p $(LOGDIR)
ifeq ($(SIM),xcelium)
	$(XR) -elaborate -l $(LOGDIR)/$(TEST)_build_xcelium.log
else
	$(VL) --binary -Wall -Wno-fatal $(VL_TRACE) --Mdir $(BUILD) -o sim 2>&1 | tee $(LOGDIR)/$(TEST)_build_verilator.log
endif

sim: build
ifeq ($(SIM),xcelium)
	$(XR) -R -l $(LOG) +seed=$(SEED) $(PLUS)
else
	$(BUILD)/sim +seed=$(SEED) +verilator+seed+$(SEED) +verilator+rand+reset+2 $(PLUS) | tee $(LOG)
endif
	@grep -qx "TEST PASSED" $(LOG) || { echo "FAIL: $(TEST) did not print TEST PASSED"; exit 1; }
	@bad=$$(grep -o 'effective seed=[0-9]*' $(LOG) | grep -cvx 'effective seed=$(SEED)' || true); \
	 test "$$bad" = 0 || { echo "FAIL: $(TEST): $$bad checker(s) ran a seed other than SEED=$(SEED) (TP-002)"; exit 1; }

run: sim

# TP-002 catching check: tb_seed at SEED=1 and 2. sim already checks +seed= arrived; here the
# simulator seed (-svseed / +verilator+seed) must also change the first unseeded $urandom.
seedcheck:
	@for s in 1 2; do \
	  $(MAKE) --no-print-directory sim TEST=tb_seed SEED=$$s SIM=$(SIM) >/dev/null 2>&1 || \
	    { echo "FAIL seedcheck ($(SIM)): make sim TEST=tb_seed SEED=$$s, see $(LOGDIR)/tb_seed_s$${s}_$(SIM).log"; exit 1; }; \
	done; \
	a=$$(grep -m1 -o 'urandom0=[0-9a-f]*' $(LOGDIR)/tb_seed_s1_$(SIM).log); \
	b=$$(grep -m1 -o 'urandom0=[0-9a-f]*' $(LOGDIR)/tb_seed_s2_$(SIM).log); \
	test -n "$$a" && test -n "$$b" || { echo "FAIL seedcheck ($(SIM)): no urandom0= line"; exit 1; }; \
	test "$$a" != "$$b" || { echo "FAIL seedcheck ($(SIM)): SEED=1 and SEED=2 both gave $$a, simulator seed not applied"; exit 1; }; \
	echo "seedcheck PASS ($(SIM)): +seed= reaches the TB; simulator seed moves urandom ($$a vs $$b)"

# Keep a separate summary so positive and expected-fail results cannot mask each other.
neg:
	@$(MAKE) --no-print-directory build TEST=tb_fifo_link SIM=verilator
	@$(MAKE) --no-print-directory build TEST=tb_scoreboard SIM=verilator
	@ulimit -c 0; mkdir -p $(LOGDIR); : > $(LOGDIR)/negative-summary.txt; fail=0; \
	for mode in bad_framing bad_vc; do \
	  case $$mode in \
	    bad_framing) expected='monitor: packet framing/order mismatch' ;; \
	    bad_vc) expected='driver: invalid command VC' ;; \
	  esac; \
	  rc=0; obj_tb_fifo_link/sim +$$mode >$(LOGDIR)/tb_fifo_link_$$mode.log 2>&1 || rc=$$?; \
	  if test $$rc -ne 0 && grep -F '%Fatal' $(LOGDIR)/tb_fifo_link_$$mode.log | grep -Fq "$$expected"; then \
	    result=PASS; else result=FAIL; fail=1; fi; \
	  printf '%s %s (exit=%s)\n' "$$mode" "$$result" "$$rc" | tee -a $(LOGDIR)/negative-summary.txt; \
	done; \
	for mode in neg_wrong_port neg_bad_payload neg_dropped_tail neg_extra_flit neg_reused_pkt_id neg_malformed_pkt; do \
	  case $$mode in \
	    neg_wrong_port)    expected='expected port=' ;; \
	    neg_bad_payload)   expected='expected=.*got=' ;; \
	    neg_dropped_tail)  expected='V08 no_flit_lost undelivered' ;; \
	    neg_extra_flit)    expected='flit\[2\] expected=' ;; \
	    neg_reused_pkt_id) expected='duplicate outstanding pkt_id' ;; \
	    neg_malformed_pkt) expected='malformed sent packet' ;; \
	  esac; \
	  rc=0; obj_tb_scoreboard/sim +$$mode >$(LOGDIR)/tb_scoreboard_$$mode.log 2>&1 || rc=$$?; \
	  if test $$rc -ne 0 && grep -Eq "$$expected" $(LOGDIR)/tb_scoreboard_$$mode.log; then \
	    result=PASS; else result=FAIL; fail=1; fi; \
	  printf '%s %s (exit=%s)\n' "$$mode" "$$result" "$$rc" | tee -a $(LOGDIR)/negative-summary.txt; \
	done; \
     rc=0; verilator --lint-only -Wall -Wno-UNDRIVEN -Wno-UNUSEDSIGNAL \
       --top-module tb_fifo_bad_depth -f tb/tests/tb_fifo_bad_depth.f \
       >$(LOGDIR)/tb_fifo_bad_depth_lint.log 2>&1 || rc=$$?; \
     if test $$rc -ne 0 && \
       grep -Fq '%Warning-USERERROR' $(LOGDIR)/tb_fifo_bad_depth_lint.log && \
       grep -Fq 'input_fifo: DEPTH must be a power of two and at least 2' $(LOGDIR)/tb_fifo_bad_depth_lint.log; then \
       echo 'fifo_bad_depth PASS (expected lint failure)' | tee -a $(LOGDIR)/negative-summary.txt; \
     else \
       echo "fifo_bad_depth FAIL (exit=$$rc)" | tee -a $(LOGDIR)/negative-summary.txt; \
       fail=1; \
     fi; \
     exit $$fail

waves:
	@f=$$(ls -t $(LOGDIR)/$(TEST)_s$(SEED).fst $(LOGDIR)/$(TEST)_s$(SEED).vcd 2>/dev/null | head -1); \
	 test -n "$$f" || { echo "no dump: make sim TEST=$(TEST) SEED=$(SEED) WAVES=1 first"; exit 1; }; \
	 gtkwave "$$f" $(wildcard tb/tests/waves/$(TEST).gtkw) &

# lint each test once, sim each seed; logs stay in logs/, one line per result in logs/summary.txt
check:
	@mkdir -p $(LOGDIR); rm -f $(LOGDIR)/summary.txt; fail=0; \
	test -n "$(TESTS)" || { echo "FAIL: no tb/tests/*.f found"; exit 1; }; \
	for t in $(TESTS); do \
	  if $(MAKE) --no-print-directory lint TEST=$$t SIM=$(SIM) >/dev/null 2>&1; then r=PASS; else r=FAIL; fail=1; fi; \
	  printf '%-20s %-8s %s  %s\n' "$$t" lint "$$r" "$(LOGDIR)/$${t}_lint_$(SIM).log" | tee -a $(LOGDIR)/summary.txt; \
	  for s in $(SEEDS); do \
	    if $(MAKE) --no-print-directory sim TEST=$$t SEED=$$s SIM=$(SIM) WAVES=$(WAVES) >/dev/null 2>&1; then r=PASS; else r=FAIL; fail=1; fi; \
	    printf '%-20s %-8s %s  %s\n' "$$t" "seed=$$s" "$$r" "$(LOGDIR)/$${t}_s$${s}_$(SIM).log" | tee -a $(LOGDIR)/summary.txt; \
	  done; \
	done; \
	exit $$fail

regress:
	@SIM=$(SIM) bash scripts/regress.sh "$(SEEDS)" "$(TESTS)"

# mutation run: every registered mutant alone on a private copy, gate = make sim's TEST PASSED
JOBS ?= 2
mutate:
	python3 scripts/mutate.py --seeds $(SEEDS) -j $(JOBS) $(MUTFLAGS)

cov:
	@echo "not yet: Phase 2"

formal:
	@echo "not yet: Phase 2"

clean:
	rm -rf obj_* xcelium_* logs xrun.history xrun.key *.shm

# Lint one RTL file standalone. Package compiled first so imports resolve; -y finds
# submodules by file name (convention 1), so a file that instantiates others lints too.
PKG ?= rtl/pkg/noc_pkg.sv
RTL_DIRS ?= rtl/front rtl/back
lint-rtl:
	@test -n "$(FILE)" || { echo "usage: make lint-rtl FILE=rtl/<path>.sv"; exit 1; }
	@test -f "$(FILE)" || { echo "no such file: $(FILE)"; exit 1; }
	@test "$(FILE)" != "$(PKG)" || { echo "package has no top module; use: make lint TEST=tb_noc_pkg"; exit 1; }
	verilator --lint-only -Wall --timescale 1ns/1ps $(addprefix -y ,$(RTL_DIRS)) \
	  $(wildcard $(PKG)) $(FILE)
