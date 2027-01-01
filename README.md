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
* Script **Show Diagrams with ProB**: show the machine hierarchy, the calls between operations, the variables read and
  written by operations and the dependencies between definitions in a preview window
* Script **Show Enabling Diagram with ProB**: show which operations can enable or disable which other operations. This
  uses the constraint solver and can take a while
* Script **Show State Space with ProB**: show the first 50 states of the machine in a preview window
* Script **Show VisB with ProB**: show the [VisB](https://prob.hhu.de/visb/) visualisation of a machine with a
  definition `VISB_JSON_FILE` or `VISB_SVG_OBJECTS`, and step through a trace. For `M.mch` this is the trace in
  `M.prob2trace`, if there is such a file, otherwise a random animation with at most 10 steps
* Scripts **Convert to Unicode** and **Convert to ASCII**: replace the operators in the selection or, if nothing is
  selected, in the whole machine, e.g., `!x.(x:NATURAL => x>=0)` by `∀x·(x∈ℕ ⇒ x≥0)`

The check scripts save the document, call `probcli` and list the problems in a BBEdit results window;
click on a problem to go to its position. The machine is not animated and its operations are not executed.
The scripts are in the submenu ProB of the Scripts menu. BBEdit cannot hide scripts depending on the language of the
document, but they show a message if the document is a Prolog program.
In BBEdit you can assign keyboard shortcuts to the scripts in the Menus & Shortcuts settings.

The diagrams (but not VisB) also need [Graphviz](https://graphviz.org) (`brew install graphviz`). Creating a diagram is
stopped after 20 seconds, the enabling diagram after 2 minutes. The state space and VisB scripts execute the
initialisation and operations of the machine, and for rules machines (`.rmch`) the diagram script executes the
initialisation. The pages do not change while you edit: run the script again. In the Terminal,
`scripts/prob_diagrams.sh FILE.mch [structure|enabling|states|visb]` prints the path of the HTML file; there you can also
set `MAX_STATES`, `VISB_STEPS` and `DIAGRAM_TIMEOUT`.

The scripts need [probcli](https://prob.hhu.de/download/) 1.16.2 (older versions have not been tested) and Java.
They look for `probcli` in your PATH, in the Homebrew folders and in `/Applications/ProB.app`.
You can also use the script in the Terminal: `scripts/prob_check.sh FILE.mch`

The Unicode conversion does not change comments, strings, identifiers and line breaks, and ProB reads both versions of
a machine in the same way. Other tools, such as Atelier B, may not accept the Unicode symbols. Lines aligned with a column
inside another line may have to be aligned again. A few operators stay in ASCII, e.g., `*`, `..`, `:=`, `<+` and `NAT`, and
Unicode symbols without ASCII version are kept, e.g., `⊇`. In the Terminal, `scripts/b-unicode --unicode FILE.mch` and
`scripts/b-unicode --ascii FILE.mch` print the converted machine.

## Features for Prolog

* Syntax colouring and completion of keywords and built-in predicates
* Predicates and grammar rules in the function menu. Clauses have to start at the beginning of a line; consecutive
  clauses of a predicate give one entry
* Script **Check with SICStus**: list syntax errors, warnings (singleton variables, clauses that are not together, ...),
  failing directives, and calls and exports of undefined predicates
* Script **Update Prolog Tags**: write a `tags` file for Search > Find Definition
* Text > **Reformat Document** and **Reformat Selection**: indent the clauses
* Go > **Named Symbol**: list the predicates and grammar rules of the document with their arity
* **Show Symbol Help**: show the head of the first clause of a predicate, the comment directly above it and its position
* While you edit, brackets, quotes and comments that are not closed and clauses without a full stop are marked

The two scripts are in the submenu Prolog of the Scripts menu.

The check saves the document and loads it with SICStus Prolog, i.e., **the directives of the file and of all files it
uses are executed**. It stops after 60 seconds. Warnings in other files are not shown, errors are.
A file without module declaration that is included by another file of the same folder is checked as part of that file.
Undefined predicates are found with `spxref`; clauses that load a file with `use_module/1` at runtime are not checked.
Search paths such as `probsrc(...)` have to be defined before a file is loaded. The script therefore first loads the
first `.sicstus_check.pl`, `pathes.pl` or `src/pathes.pl` that it finds in the folder of the file or in a folder above it.
ProB comes with `src/pathes.pl`; for other projects, put your `user:file_search_path/2` clauses in `.sicstus_check.pl`.

SICStus is taken from the PATH of your login shell, otherwise the newest `/usr/local/sicstus4.*` is used.
In the Terminal: `scripts/sicstus_check.sh FILE.pl`; there you can also set `SICSTUS` and `SICSTUS_CHECK_TIMEOUT`.

**Update Prolog Tags** finds the predicates, grammar rules and dynamic declarations of all Prolog files in the git
repository of the front document (or in its folder, if it is not in a repository) and writes them to the file `tags` at
the top of it. Then select a predicate and use Search > Find Definition, or Definitions in the contextual menu. If
there are several predicates with this name, BBEdit shows a list with their arguments. The names are also used for
completion. Predicates defined as operators (`X <:> Y :- ...`) are not included. Run the script again after larger
changes, and add `tags` to your `.gitignore` or `.git/info/exclude`.
In the Terminal: `scripts/prolog_tags.sh FOLDER`

**Reformat Document** only changes the white space at the beginning of lines and removes it at the end,
except in quotes that continue on the next line. The body of a clause is indented like most
clauses of the file (otherwise by 4 spaces), arguments and goals in brackets are aligned with the first one, and `->`, `;`
and closing brackets at the beginning of a line with the opening bracket. Comments starting in the first column, comments
between clauses, block comments and text in quotes are kept. If a bracket or quote is not closed, nothing is changed.

The number of problems is shown by the coloured dot next to the function popup in the navigation bar. Only the first
problem of a file is shown, and a green dot does not mean that there are no other errors: use **Check with SICStus** to find
them. As in SICStus, a line break in quotes needs a `\` before it. Files with more than 5 million characters are not checked.

**Show Symbol Help** first looks for a predicate with this name and number of arguments in the document, and then in the
files it loads, which are found with the file `tags` written by **Update Prolog Tags**. Help for built-in predicates and
libraries is taken from the manual that comes with SICStus (the newest `/usr/local/sicstus4.*`). If all this fails, the
predicate is looked up in the other files of the project.

The last four features are provided by the small language server `scripts/prolog-indenter`, which needs nothing but the
Perl of macOS. In the Terminal, `scripts/prolog-indenter FILE.pl` prints the indented file (`PROLOG_INDENT` sets the
indentation of the bodies), `--symbols FILE.pl` the predicates and `--check FILE.pl` the first problem.

BBEdit treats `.pl` files as Perl by default. To use the Prolog module for them, choose Prolog for the suffix `pl` in
the Languages settings of BBEdit.

## Installing with make

`make install` installs the language modules, the scripts and the Prolog indenter (as `ProB.bbpackage`) in the support folder of BBEdit:
`~/Dropbox/Application Support/BBEdit/` if that folder exists, otherwise `~/Library/Application Support/BBEdit/`.
Only modules that differ from the installed ones are replaced; the old versions are kept in `backup/`.
Relaunch BBEdit afterwards.

### Language server

With the [B language server](https://github.com/hhu-stups/b-language-server), BBEdit shows errors, warnings and
undischarged well-definedness proof obligations whenever you open or save a machine, and completes identifiers,
keywords and LaTeX commands (`\in` to `∈`). Since commit `0ba5b08`, the server also provides:

* **Go to Definition**: for identifiers, operations, definitions, machine names and definition files, also in other
  files and for local variables; in a refinement, the declaration in the refined machine
* **Show Symbol Help**: type (determined by ProB), declaration and comment of an identifier, or an explanation of an
  operator or keyword
* the symbols of the document, for the list in Go > Named Symbol
* **Reformat Document** and **Reformat Selection**: indent clauses, operations and blocks. Only the white space at the
  beginning of lines is changed, and the alignment within an expression is kept (since commit `ca7a546`). Since
  commit `2108cbf`, white space at the end of lines is removed

It needs Java 17 or newer and brings its own version of ProB.

1. Build the server with `./gradlew shadowJar`; commit `cd58015` (31 December 2026) or newer is required, as older
   versions do not work reliably with BBEdit. For the features in the list above, commit `0ba5b08` (1 January 2027)
   or newer is needed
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
