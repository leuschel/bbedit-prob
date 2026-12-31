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
BACKUP := backup/$(shell date +%Y%m%d-%H%M%S)

.PHONY: install diff copy

# Install the scripts as a BBEdit package and all language modules that differ from the installed ones.
# Replaced modules are kept in backup/. Relaunch BBEdit afterwards.
install:
	plutil -lint -s $(MODULES)
	bash -n scripts/prob_check.sh
	mkdir -p "$(BBMODULES)" "$(BBSCRIPTS)"
	sed 's/^CHECK=.*/CHECK="-lint"/' scripts/prob_check.sh > "$(BBSCRIPTS)/Check with ProB.sh"
	sed 's/^CHECK=.*/CHECK="-wd-check"/' scripts/prob_check.sh > "$(BBSCRIPTS)/Check Well-Definedness with ProB.sh"
	chmod +x "$(BBSCRIPTS)/Check with ProB.sh" "$(BBSCRIPTS)/Check Well-Definedness with ProB.sh"
	@for f in $(MODULES); do \
		t="$(BBMODULES)/$$f"; \
		cmp -s "$$f" "$$t" && continue; \
		if [ -e "$$t" ]; then mkdir -p "$(BACKUP)" && cp -p "$$t" "$(BACKUP)/" || exit 1; fi; \
		echo "installing $$f"; \
		cp "$$f" "$$t" || exit 1; \
	done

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