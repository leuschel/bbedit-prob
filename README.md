# bbedit-prob
BBedit Language Modules from the ProB Team

This project contains various BBEdit codeless language module for formal method formalisms supported by the  [ProB tool](http://stups.hhu.de/ProB/w/The_ProB_Animator_and_Model_Checker "ProB tool").
It also includes a language module for Prolog.
All language modules can definitely be improved and contributions and suggestions are welcome.

	
The files were built from the BBEedit Template.

## Features for B machines

* Syntax colouring and completion of keywords, ProB preferences and external functions
* Operations in the function menu, as well as `RULE`, `COMPUTATION` and `FUNCTION` in rules machines
* Script **Check with ProB**: parse, type check and run ProB's static checks
* Script **Check Well-Definedness with ProB**: list the proof obligations that ProB cannot discharge

The scripts save the document, call `probcli` and list the problems in a BBEdit results window;
click on a problem to go to its position. The machine is not animated and its operations are not executed.
In BBEdit you can assign keyboard shortcuts to the scripts in the Menus & Shortcuts settings.

The scripts need [probcli](https://prob.hhu.de/download/) 1.16.2 (older versions have not been tested) and Java.
They look for `probcli` in your PATH, in the Homebrew folders and in `/Applications/ProB.app`.
You can also use the script in the Terminal: `scripts/prob_check.sh FILE.mch`

## Installing with make

`make install` installs the language modules and the scripts (as `ProB.bbpackage`) in the support folder of BBEdit:
`~/Dropbox/Application Support/BBEdit/` if that folder exists, otherwise `~/Library/Application Support/BBEdit/`.
Only modules that differ from the installed ones are replaced; the old versions are kept in `backup/`.
Relaunch BBEdit afterwards.

### Language server

With the [B language server](https://github.com/hhu-stups/b-language-server), BBEdit shows errors, warnings and
undischarged well-definedness proof obligations whenever you open or save a machine, and completes identifiers,
keywords and LaTeX commands (`\in` to `∈`). It needs Java 17 or newer and brings its own version of ProB.

1. Build the server with `./gradlew shadowJar`; commit `cd58015` (31 December 2026) or newer is required, as older
   versions do not work reliably with BBEdit
2. `make install-server JAR=path/to/b-language-server-all.jar` (on each computer)
3. `make install` and relaunch BBEdit

The result is the coloured dot with the number of problems next to the function popup in the navigation bar (green: no
problems); click on it to see them. Problems in included machines are shown in those files.

Without the server everything else still works. If there are problems, look at the log file
`LanguageServerProtocol-...` in the folder shown by BBEdit > Folders > Logs.

## Installing only the language modules
The files equires BBEdit 8.0 or higher. To install, copy the corresponding file(s) ending with <tt>.plist</tt> to:

* ~/Library/Application Support/BBEdit/Language Modules/
* or /Users/leuschel/Dropbox/Application Support/BBEdit/Language Modules in case you sync with DropBox

and relaunch BBEdit.
