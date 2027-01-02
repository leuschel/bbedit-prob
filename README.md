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
* Script **Model Check with ProB**: search for invariant violations, deadlocks and other errors, and list the steps that
  lead to the error
* Script **Evaluate Selection with ProB**: show the value of the selected expression or predicate in the initial state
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

**Model Check with ProB** executes the operations of the machine and stops after 60 seconds (`MC_TIMEOUT` in the Terminal). If
there is an error, the first lines of the results are its causes, e.g., the violated part of the invariant, followed by the
steps of the trace (at most the last 50) with the new values of the variables; click on a step to go to the operation. If a
machine has a definition `GOAL`, the search also stops when it is satisfied. Without an error, the number of states is shown, and
whether these are all states. Deadlocks are not reported for rules machines and for machines without operations.
In the Terminal: `scripts/prob_modelcheck.sh FILE.mch`

**Evaluate Selection with ProB** loads the machine and computes its first initial state, so sets, constants, variables and
definitions of the machine can be used. For a predicate with other identifiers, ProB looks for values that satisfy it, e.g.,
`zz:1..3 & zz>xx`. An operator before or after the selection, such as `&`, is ignored. If nothing is selected, BBEdit asks for
an expression; the identifier at the insertion point is suggested. It stops after 30 seconds (`EVAL_TIMEOUT`).
In the Terminal: `scripts/prob_eval.sh FILE.mch EXPRESSION`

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
* Script **Run Prolog Tests**: run the PlUnit tests of the document and list those that fail
* Script **Add Import**: import the predicate at the insertion point with `use_module`
* Script **Find Dead Code**: list the predicates of the project that are never used
* Script **Update Prolog Tags**: write a `tags` file for Search > Find Definition
* Text > **Reformat Document** and **Reformat Selection**: indent the clauses
* Go > **Named Symbol**: list the predicates and grammar rules of the document with their arity
* **Show Symbol Help**: show the head of the first clause of a predicate, the comment directly above it and its position
* **Find References to Selected Symbol**: list the calls and declarations of a predicate in all files of the project
* **Rename Symbol**: rename a predicate in all files of the project
* Completion of predicates with their arguments, and of the variables of the clause
* While you edit, brackets, quotes and comments that are not closed, clauses without a full stop and variables that occur
  only once in a clause (singleton variables) are marked, as are calls of predicates that are neither defined nor imported, and
  imported predicates that are not used

The five scripts are in the submenu Prolog of the Scripts menu.

The check saves the document and loads it with SICStus Prolog, i.e., **the directives of the file and of all files it
uses are executed**. It stops after 60 seconds. Warnings in other files are not shown, errors are.
A file without module declaration that is included by another file of the same folder is checked as part of that file.
Undefined predicates are found with `spxref`; clauses that load a file with `use_module/1` at runtime are not checked.
Search paths such as `probsrc(...)` have to be defined before a file is loaded. The script therefore first loads the
first `.sicstus_check.pl`, `pathes.pl` or `src/pathes.pl` that it finds in the folder of the file or in a folder above it.
ProB comes with `src/pathes.pl`; for other projects, put your `user:file_search_path/2` clauses in `.sicstus_check.pl`.

SICStus is taken from the PATH of your login shell, otherwise the newest `/usr/local/sicstus4.*` is used.
In the Terminal: `scripts/sicstus_check.sh FILE.pl`; there you can also set `SICSTUS` and `SICSTUS_CHECK_TIMEOUT`.

**Run Prolog Tests** saves the document, loads it like **Check with SICStus** and runs its test units. If the document has
no tests, they are taken from a file with a similar name in the same folder: for `M.pl` this is `M.plt`, `M_test.pl`,
`M_tests.pl` or `test_M.pl`. The tests are stopped after 5 minutes. If something has to be done before the tests, put the
directives in a file `.prolog_tests.pl` in the folder of the document or a folder above it. For the sources of ProB,
`startup_prob` is called, and `prob_cli` is loaded if the test file mentions it, which takes some seconds.
In the Terminal: `scripts/sicstus_check.sh FILE.pl tests`; there you can also set `SICSTUS_TEST_TIMEOUT`.

**Add Import** looks for the modules of the project and the SICStus libraries that export the predicate; if there are several,
BBEdit shows a list. The predicate is added to the `use_module` directive of the module, or a new directive is written
after the other ones at the beginning of the file. The module is written as in the other files of the folder or project, e.g.,
`probsrc(tools)`. Directives between `:- if` and `:- endif` are not changed. The document is not saved.
In the Terminal: `scripts/prolog_add_import.pl FILE.pl NAME/ARITY [MODULE]` prints the changed file.

**Find Dead Code** reads all Prolog files of the project (the git repository of the front document, or the folder with the file
`tags`); nothing is executed, and for ProB it takes about ten seconds. The results of the front document are shown first.

* Warnings: predicates that nothing in the project uses, that are only used by such predicates, or that are only changed with
  `assert` and `retractall` but never read
* Notes: predicates that are exported (or are in a file without module declaration) but not used in the project, and predicates
  that are only used by tests, i.e., by PlUnit tests and by directives such as `:- assert_must_succeed(...)`

Directives, hooks such as `portray/1`, predicates declared with `:- public`, and exported predicates whose name occurs in
other source files of the repository (Tcl, C, Java, shell scripts, ...) are taken as used. So are predicates whose name occurs as data, because
they may be called with `call/N`: with the option `--all`, those that are never called directly are listed as well. Names
that are put together at runtime are only recognised in simple uses of `atom_concat/3`, and programs outside of the repository are not
known, so check a predicate before you delete it. If a predicate is called in a way that is not found, declare it with
`:- public` to keep it out of the list.
In the Terminal: `scripts/prolog_dead_code.pl [--all] FOLDER` or `FILE.pl` for the predicates of one file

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

The number of problems is shown by the coloured dot next to the function popup in the navigation bar. Of brackets, quotes and
full stops only the first problem of a file is shown, and a green dot does not mean that there are no other errors: use
**Check with SICStus** to find them. As in SICStus, a line break in quotes needs a `\` before it, and variables starting with
`_` are not reported as singletons; the directives `:- set_prolog_flag(single_var_warnings, off)` and
`:- style_check(-singleton)` are respected. Files with more than 5 million characters are not checked.

Calls of undefined predicates and unused imports are only marked in modules. Calls are not marked if the file loads something that
cannot be found (e.g., a library if SICStus is not installed) or loads files at runtime, and not between `:- if` and
`:- endif`; predicates that occur as `Name/Arity` in the file are taken as defined. An import is taken as used if its name
occurs anywhere else, except in calls with another number of arguments.

**Find References to Selected Symbol** searches the Prolog files of the git repository of the document (or of the folder with
the file `tags`, or else of the folder of the document) for the predicate with this name and number of arguments. This takes a few
seconds for a project like ProB. Goals in arguments of built-in predicates such as `findall/3`, of `maplist/3` etc. and of
predicates with a `meta_predicate` declaration are found; terms that are only data are not listed. If another module
has a predicate with the same name, its uses are left out if the import directives make this clear. Goals that are constructed at
runtime are not found. In the Terminal: `scripts/prolog-indenter --references NAME/ARITY FILE.pl`

**Rename Symbol** changes the clauses and calls of a predicate with this number of arguments, and its entries in export and import
lists and in declarations such as `dynamic` or `block`. If other modules have a predicate with the same name, they are not
changed. Renaming is refused for built-in and library predicates, operators and hooks such as `portray/1`, and if the new name is already
used in one of the files. Names that do not start with a small letter have to be written in single quotes. Places where the
name is only data, or is put together with `atom_concat/3`, are not changed, but are shown in a message: check
them, as the predicate may be called there. Files ignored by git are not searched. In the Terminal, the changes are only listed:
`scripts/prolog-indenter --rename NAME/ARITY NEW-NAME FILE.pl`

**Completion** offers the predicates of the document, of the files it loads, of SICStus (from its manual) and of the
rest of the project, in this order. Predicates of other files are taken from the file `tags`. In import and export lists,
`Name/Arity` is inserted.

**Show Symbol Help** first looks for a predicate with this name and number of arguments in the document, and then in the
files it loads, which are found with the file `tags` written by **Update Prolog Tags**. Help for built-in predicates and
libraries is taken from the manual that comes with SICStus (the newest `/usr/local/sicstus4.*`). If all this fails, the
predicate is looked up in the other files of the project.

The features after the scripts are provided by the small language server `scripts/prolog-indenter`, which needs nothing but the
Perl of macOS. In the Terminal, `scripts/prolog-indenter FILE.pl` prints the indented file (`PROLOG_INDENT` sets the
indentation of the bodies), `--symbols FILE.pl` the predicates and `--check FILE.pl` the problems.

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
* **Find References to Selected Symbol**: all uses in the machines and definition files of the same folder, in open
  documents and in the files used by the machine, including refinements
* **Rename Symbol**: change an identifier, operation or definition in all these files. It is refused if the new name is
  already used or the meaning would change. Machines, prefixes and fields of records cannot be renamed. Names in
  strings (e.g., LTL formulas), traces and VisB files are not changed
* Completion that depends on the position: the parameters, variables, constants, sets, operations and definitions that can
  be used there, also those of included, seen and refined machines and of definition files; names after a prefix (`m.`), fields of records
  (`r'`), names of machines after `SEES`, `INCLUDES` etc., and in a refinement the operations that are still missing.
  This also works while the machine contains errors (since commit `d921a47`)
* **Show Symbol Help**: type (determined by ProB), declaration and comment of an identifier, or an explanation of an
  operator or keyword
* the symbols of the document, for the list in Go > Named Symbol
* **Reformat Document** and **Reformat Selection**: indent clauses, operations and blocks. Only the white space at the
  beginning of lines is changed, and the alignment within an expression is kept (since commit `ca7a546`). Since
  commit `2108cbf`, white space at the end of lines is removed

It needs Java 17 or newer and brings its own version of ProB.

1. Build the server with `./gradlew shadowJar`; commit `cd58015` (31 December 2026) or newer is required, as older
   versions do not work reliably with BBEdit. For the features in the list above, commit `0ba5b08` (1 January 2027)
   or newer is needed; finding references and renaming need commit `9c00cf9` or newer, and the completion described
   above commit `d921a47` or newer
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
