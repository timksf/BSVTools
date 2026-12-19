ifeq ($(BUILDDIR),)
	BUILDDIR=build
endif
SILENTCMD=
ifndef VERBOSE
	SILENTCMD=@
endif

ZIP:=$(shell which zip 2>/dev/null)
ifeq (, $(ZIP))
$(warning "No zip in $(PATH), make ip will not generate zip file")
endif

OUTFILE?=out
PWD=$(CURDIR)
SRCDIR?=$(PWD)/src
BSV=bsc

BSV_TOOLS_PY:=$(BSV_TOOLS)/scripts/bsvTools.py
BSV_DEPS:=$(BSV_TOOLS)/scripts/bsvDeps.py

BASH:=$(shell which bash)
RM:=$(shell which rm)
MKDIR:=$(shell which mkdir)

BSV_INCLUDEDIR?=$(PWD)/include

USED_DIRECTORIES := $(BUILDDIR) $(BSV_INCLUDEDIR) $(EXTRA_DIRS)

EMPTY :=
SPACE := $(EMPTY) $(EMPTY)
join-with = $(subst $(SPACE),$1,$(strip $2))

LIBRARIES_BASE = %/Libraries $(SRCDIR) $(TEST_DIR) $(EXTRA_BSV_LIBS) $(BSV_INCLUDEDIR)
LIBRARIES=$(call join-with,:,$(LIBRARIES_BASE))

CXXFLAGS:=$(CXXFLAGS_EXTRA)
ifdef CXX_COMPAT
CXXFLAGS += -D_GLIBCXX_USE_CXX11_ABI=0 
endif

ifdef CXX_NO_OPT
CXXFLAGS += -O0
else
CXXFLAGS += -O3
endif

ifndef PARALLEL_SIM_LINK
PARALLEL_SIM_LINK:=8
endif

BSC_FLAGS=-parallel-sim-link $(PARALLEL_SIM_LINK) \
          $(EXTRA_FLAGS)

ifdef VERBOSE
BSC_FLAGS += -v
endif

ifeq ($(SIM_TYPE), VERILOG)
VERILOGDIR?=$(BUILDDIR)/verilog
override VERILOGDIR:=$(abspath $(VERILOGDIR))
EXTRA_VERILOG_LIBS?=
VSIM?=modelsim
BASEPARAMS=-verilog -vdir $(VERILOGDIR) -vsearch +:$(EXTRA_VERILOG_LIBS) -vsim $(VSIM)
BASEPARAMS_SIM=-verilog -vdir $(VERILOGDIR) -vsearch +:$(EXTRA_VERILOG_LIBS) -vsim $(VSIM)
COMPILE_FLAGS=-fdir $(PWD) -simdir $(BUILDDIR) -bdir $(BUILDDIR) -info-dir $(BUILDDIR) -p $(LIBRARIES)
COMPLETE_FLAGS=$(BASEPARAMS) $(COMPILE_FLAGS)
USED_DIRECTORIES += $(VERILOGDIR)
BSC_FLAGS += -D VERILOG

ifdef VIVADO_ADD_PARAMS
VIVADO_ADD_PARAMS := --additional $(VIVADO_ADD_PARAMS)
endif

ifdef VIVADO_INCLUDES
VIVADO_INCLUDES := --includes $(VIVADO_INCLUDES)
endif

ifdef CONSTRAINT_FILES
CONSTRAINT_FILES := --constraints $(CONSTRAINT_FILES)
endif

ifdef IGNORE_MODULES
	EXCLUDED_VIVADO := --exclude  $(addsuffix .v, $(IGNORE_MODULES))
endif

ip_clean:
	$(RM) -rf $(BUILDDIR)/ip/$(PROJECT_NAME)
	$(RM) -f $(BUILDDIR)/ip/$(PROJECT_NAME).zip

ip: compile_top ip_clean
	@echo "Creating IP $(PROJECT_NAME)"
	$(SILENTCMD)cd $(BUILDDIR); $(BSV_TOOLS_PY) . mkVivado $(PROJECT_NAME) $(TOP_MODULE) --verilog_dir $(VERILOGDIR) $(VERILOGDIR_EXTRAS) $(EXCLUDED_VIVADO) $(VIVADO_ADD_PARAMS) $(VIVADO_INCLUDES) $(CONSTRAINT_FILES)
ifneq (, $(ZIP))
	$(SILENTCMD)cd $(BUILDDIR)/ip && $(ZIP) -r $(PROJECT_NAME).zip $(PROJECT_NAME)
endif

compile_top: $(BUILDDIR)/bsc_defines | directories
	$(SILENTCMD)$(BSV) -elab -verilog $(COMPLETE_FLAGS) $(BSC_FLAGS) -g $(TOP_MODULE) -u $(SRCDIR)/$(MAIN_MODULE).bsv

ifdef PART
VIVADO_PART:= --part $(PART)
endif

ifdef SCRIPT
VIVADO_SCRIPT:= --script $(SCRIPT)
endif

vivado_tcl_clean:
	$(RM) -rf $(BUILDDIR)/$(PROJECT_NAME)

vivado_tcl: compile_top vivado_tcl_clean clean
	$(SILENTCMD)cd $(BUILDDIR); $(BSV_TOOLS_PY) $(PWD) \
	mkVivadoTCL $(PROJECT_NAME) \
				$(TOP_MODULE) \
				--verilog_dir $(VERILOGDIR) $(VERILOGDIR_EXTRAS) \
				$(EXCLUDED_VIVADO) \
				$(VIVADO_INCLUDES) \
				$(VIVADO_PART) \
				$(VIVADO_SCRIPT)

ifdef SYNTH_TARGET
SYNTH_TARGET := --synth_and_target $(SYNTH_TARGET)
endif

ifdef PNR_OPTIONS
PNR_OPTIONS := --pnr_options "$(PNR_OPTIONS)"
endif

ifdef YOSYS_CUSTOM_COMMANDS
YOSYS_CUSTOM_COMMANDS:= --yosys_commands "$(YOSYS_CUSTOM_COMMANDS)"
endif

ifdef RENDER_NETLIST
RENDER_NETLIST:= --render_netlist $(RENDER_NETLIST)
endif

ifdef RENDER_CONVERT
RENDER_CONVERT:= --render_convert $(RENDER_CONVERT)
endif

ifdef YOSYS_VERILOG_INCLUDES
YOSYS_VERILOG_INCLUDES:= --includes $(YOSYS_VERILOG_INCLUDES)
endif

verilog_clean:
	$(RM) -rf $(VERILOGDIR)

yosys_clean:
	$(RM) -f $(BUILDDIR)/$(PROJECT_NAME)*
	$(RM) -rf $(BUILDDIR)/synth/$(PROJECT_NAME)

yosys: compile_top
	$(SILENTCMD)$(MAKE) yosys_clean clean
	$(SILENTCMD)cd $(BUILDDIR); $(BSV_TOOLS_PY) $(PWD) \
		mkYosys $(PROJECT_NAME) \
				$(TOP_MODULE) \
				--verilog_dir $(VERILOGDIR) $(VERILOGDIR_EXTRAS) \
				$(CONSTRAINT_FILES) \
				$(SYNTH_TARGET) \
				$(PNR_OPTIONS) \
				$(DO_SYNTH) \
				$(YOSYS_CUSTOM_COMMANDS) \
				$(RENDER_NETLIST) \
				$(RENDER_CONVERT) \
				$(YOSYS_VERILOG_INCLUDES)

# LibreLane flow on the Verilog of TOP_MODULE, see mkLibreLane in bsvTools.py for the design folder
#   LIBRELANE_CONFIG  config files, later ones override earlier ones
#   LIBRELANE_FILES   chip top, SDC, LEF, GDS: copied into the design folder (dir:: in the configs)
#   LIBRELANE_PDK     PDK name, with PDK_ROOT for a manually installed one
#   LIBRELANE_ARGS    further arguments, e.g. "--to OpenROAD.Floorplan"
LIBRELANE      ?= librelane
LIBRELANE_TAG  ?= run
LIBRELANE_CALL  = $(SILENTCMD)cd $(BUILDDIR); $(BSV_TOOLS_PY) $(PWD) \
	mkLibreLane $(PROJECT_NAME) \
				$(TOP_MODULE) \
				--verilog_dir $(VERILOGDIR) $(VERILOGDIR_EXTRAS) \
				$(if $(LIBRELANE_CONFIG),--configs $(LIBRELANE_CONFIG)) \
				$(if $(LIBRELANE_FILES),--design_files $(LIBRELANE_FILES)) \
				--librelane "$(LIBRELANE)" \
				--librelane_args="$(LIBRELANE_ARGS)" \
				--run_tag $(LIBRELANE_TAG) \
				--pdk "$(LIBRELANE_PDK)" \
				--pdk_root "$(PDK_ROOT)"

.PHONY: librelane librelane_setup librelane_summary
librelane: compile_top
	$(LIBRELANE_CALL) --step run

# only the design folder
librelane_setup: compile_top
	$(LIBRELANE_CALL) --step setup

librelane_summary:
	$(LIBRELANE_CALL) --step summary

else
BASEPARAMS=-sim
BASEPARAMS_SIM=$(BASEPARAMS)
COMPILE_FLAGS=-fdir $(PWD) -simdir $(BUILDDIR) -bdir $(BUILDDIR) -info-dir $(BUILDDIR) -p $(LIBRARIES)
COMPLETE_FLAGS=$(BASEPARAMS) $(COMPILE_FLAGS)
endif

SRCS=$(wildcard $(SRCDIR)/*.bsv)
ifdef TEST_DIR
SRCS+=$(wildcard $(TEST_DIR)/*.bsv)
endif
$(shell $(BSV_DEPS) $(SRCDIR) $(BUILDDIR) "$(RUN_TEST)" $(TEST_DIR) > .deps)
include .deps

$(USED_DIRECTORIES):
	$(MKDIR) -p $@

.DEFAULT_GOAL := all
DEFAULT_TARGET ?= sim
all: $(DEFAULT_TARGET)

.PHONY: force
$(BUILDDIR)/bsc_defines: force | directories
	@echo '$(shell echo $(BSC_FLAGS) | sed -r "s/'/'\\\''/g")' | cmp -s - $@ || (echo '$(shell echo $(BSC_FLAGS) | sed -r "s/'/'\\\''/g")' > $@ ; $(MAKE) clean_project)

directories: $(USED_DIRECTORIES)

compile: $(BUILDDIR)/bsc_defines | directories
	$(SILENTCMD)$(BSV) -elab $(COMPLETE_FLAGS) $(BSC_FLAGS) -g $(TESTBENCH_MODULE) -u $(TESTBENCH_FILE)

$(BUILDDIR)/$(OUTFILE): compile
	@echo Linking $@...
	$(SILENTCMD)cd $(BUILDDIR); CXXFLAGS="$(CXXFLAGS)" $(BSV) -e $(TESTBENCH_MODULE) -o $(notdir $@) $(BSC_FLAGS) $(BASEPARAMS_SIM) $(addprefix -l , $(EXTRA_LIBRARIES)) $(C_FILES) $(CPP_FILES)
	@echo Linking finished

sim: $(BUILDDIR)/$(OUTFILE)
	@echo Simulating $<
	$(SILENTCMD)cd $(BUILDDIR) && $(BASH) -o pipefail -c './$(OUTFILE) $(RUN_FLAGS) | tee simresult.tmp; retVal=$$?; if grep -q "ERROR" simresult.tmp; then retVal=1; fi; $(RM) simresult.tmp; exit $${retVal}'

clean:
	@echo "Cleaning working files"
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/*.cxx
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/*.h
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/*.sched
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/*.bo
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/*.ba
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/*.o
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/*.so
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/$(OUTFILE)

# clean build files except libraries
BINS=$(addprefix $(BUILDDIR)/,$(notdir $(basename $(SRCS))))
# also add libraries which specifically request a rebuild
BINS+=$(addprefix $(BUILDDIR)/,$(notdir $(basename $(REBUILD_LIBRARIES))))
clean_project:
	$(SILENTCMD)$(RM) -f $(addsuffix .bo,$(BINS))
	$(SILENTCMD)$(RM) -f $(addsuffix .ba,$(BINS))
	$(SILENTCMD)$(RM) -f $(addsuffix .o,$(BINS))
	$(SILENTCMD)$(RM) -f $(BUILDDIR)/$(OUTFILE)

clean_all: clean
	@echo "Cleaning all files"
	$(SILENTCMD)$(RM) -rf $(BUILDDIR)
