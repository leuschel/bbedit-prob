DROPBOX=~/Dropbox/Application\ Support/BBEdit/Language\ Modules
FILES = prolog.plist \
	CSP.plist \
	BMachines.plist \
	TLASpecs.plist
DFILES = $(DROPBOX)/prolog.plist \
	$(DROPBOX)/CSP.plist \
	$(DROPBOX)/BMachines.plist \
	$(DROPBOX)/TLASpecs.plist
MODULES = $(wildcard *.plist)
# BBEdit uses the support folder in Dropbox instead of the one in ~/Library, if it exists
BBSUPPORT = $(shell d="$(HOME)/Dropbox/Application Support/BBEdit"; \
	[ -d "$$d" ] || d="$(HOME)/Library/Application Support/BBEdit"; echo "$$d")
BBMODULES = $(BBSUPPORT)/Language Modules
BBSCRIPTS = $(BBSUPPORT)/Packages/ProB.bbpackage/Contents/Scripts
BBSERVERS = $(BBSUPPORT)/Packages/ProB.bbpackage/Contents/Language Servers
# the jar is large and therefore not kept in the (possibly synchronised) BBEdit folder
SERVERDIR = $(HOME)/Library/Application Support/b-language-server
JAR = ../../../JAVAPROB/b_language_server/build/libs/b-language-server-all.jar
BACKUP := backup/$(shell date +%Y%m%d-%H%M%S)

.PHONY: install install-server diff copy

# Install the scripts as a BBEdit package and all language modules that differ from the installed ones.
# Replaced modules are kept in backup/. Relaunch BBEdit afterwards.
install:
	plutil -lint -s $(MODULES)
	bash -n scripts/prob_check.sh
	bash -n scripts/sicstus_check.sh
	bash -n scripts/prolog_tags.sh
	bash -n scripts/prob_diagrams.sh
	bash -n scripts/prob_modelcheck.sh
	bash -n scripts/prob_eval.sh
	bash -n scripts/b-language-server
	perl -c scripts/prolog-indenter
	perl -c scripts/b-unicode
	perl -c scripts/prolog_add_import.pl
	perl -c scripts/prolog_dead_code.pl
	mkdir -p "$(BBMODULES)" "$(BBSCRIPTS)/ProB" "$(BBSCRIPTS)/Prolog" "$(BBSERVERS)"
	# BBEdit sorts by name and does not show the prefix NN); an empty folder ending in -*** is a separator
	mkdir -p "$(BBSCRIPTS)/ProB/05)-***" "$(BBSCRIPTS)/ProB/10)-***"
	cp -p scripts/b-language-server scripts/prolog-indenter "$(BBSERVERS)/"
	sed 's/^CHECK=.*/CHECK="-lint"/' scripts/prob_check.sh > "$(BBSCRIPTS)/ProB/01)Check with ProB.sh"
	sed 's/^CHECK=.*/CHECK="-wd-check"/' scripts/prob_check.sh > "$(BBSCRIPTS)/ProB/02)Check Well-Definedness with ProB.sh"
	sed 's/^MODE="[a-z]*"/MODE="structure"/' scripts/prob_diagrams.sh > "$(BBSCRIPTS)/ProB/06)Show Diagrams with ProB.sh"
	sed 's/^MODE="[a-z]*"/MODE="states"/' scripts/prob_diagrams.sh > "$(BBSCRIPTS)/ProB/08)Show State Space with ProB.sh"
	sed 's/^MODE="[a-z]*"/MODE="enabling"/' scripts/prob_diagrams.sh > "$(BBSCRIPTS)/ProB/07)Show Enabling Diagram with ProB.sh"
	sed 's/^MODE="[a-z]*"/MODE="visb"/' scripts/prob_diagrams.sh > "$(BBSCRIPTS)/ProB/09)Show VisB with ProB.sh"
	sed "s/^my .MODE = .*/my \$$MODE = 'unicode';/" scripts/b-unicode > "$(BBSCRIPTS)/ProB/11)Convert to Unicode.pl"
	sed "s/^my .MODE = .*/my \$$MODE = 'ascii';/" scripts/b-unicode > "$(BBSCRIPTS)/ProB/12)Convert to ASCII.pl"
	sed 's/^MODE="[a-z]*"/MODE="check"/' scripts/sicstus_check.sh > "$(BBSCRIPTS)/Prolog/Check with SICStus.sh"
	sed 's/^MODE="[a-z]*"/MODE="tests"/' scripts/sicstus_check.sh > "$(BBSCRIPTS)/Prolog/Run Prolog Tests.sh"
	cp scripts/prolog_tags.sh "$(BBSCRIPTS)/Prolog/Update Prolog Tags.sh"
	cp scripts/prolog_add_import.pl "$(BBSCRIPTS)/Prolog/Add Import.pl"
	cp scripts/prolog_dead_code.pl "$(BBSCRIPTS)/Prolog/Find Dead Code.pl"
	cp scripts/prob_modelcheck.sh "$(BBSCRIPTS)/ProB/03)Model Check with ProB.sh"
	cp scripts/prob_eval.sh "$(BBSCRIPTS)/ProB/04)Evaluate Selection with ProB.sh"
	chmod +x "$(BBSCRIPTS)"/ProB/*.sh "$(BBSCRIPTS)"/ProB/*.pl "$(BBSCRIPTS)"/Prolog/*.sh "$(BBSCRIPTS)"/Prolog/*.pl
	# earlier versions put the scripts directly into the Scripts menu
	cd "$(BBSCRIPTS)" && rm -f "Check with ProB.sh" "Check Well-Definedness with ProB.sh" "Show Diagrams with ProB.sh" \
		"Show State Space with ProB.sh" "Show Enabling Diagram with ProB.sh" "Show VisB with ProB.sh" \
		"Check with SICStus.sh" "Update Prolog Tags.sh"
	# earlier versions did not number the scripts in the submenu ProB
	cd "$(BBSCRIPTS)/ProB" && rm -f "Check with ProB.sh" "Check Well-Definedness with ProB.sh" "Model Check with ProB.sh" \
		"Evaluate Selection with ProB.sh" "Show Diagrams with ProB.sh" "Show Enabling Diagram with ProB.sh" \
		"Show State Space with ProB.sh" "Show VisB with ProB.sh" "Convert to Unicode.pl" \
		"Convert to ASCII.pl"
	@for f in $(MODULES); do \
		t="$(BBMODULES)/$$f"; \
		cmp -s "$$f" "$$t" && continue; \
		if [ -e "$$t" ]; then mkdir -p "$(BACKUP)" && cp -p "$$t" "$(BACKUP)/" || exit 1; fi; \
		echo "installing $$f"; \
		cp "$$f" "$$t" || exit 1; \
	done

# install the jar of the B language server on this computer: make install-server JAR=path/to/b-language-server-all.jar
install-server:
	mkdir -p "$(SERVERDIR)"
	cp "$(JAR)" "$(SERVERDIR)/b-language-server-all.jar.new"
	mv -f "$(SERVERDIR)/b-language-server-all.jar.new" "$(SERVERDIR)/b-language-server-all.jar"

diff:
	@echo "Diffing files from Dropbox"
	for pfile in $(FILES); do \
		echo $$pfile ; \
		diff $(DROPBOX)/$$pfile ./$$pfile; \
		done
copy:
	@echo "Copying files from Dropbox"
	for pfile in $(FILES); do \
		echo $(DROPBOX)/$$pfile ; \
		cp $(DROPBOX)/$$pfile ./ ; \
		done