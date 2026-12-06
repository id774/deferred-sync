# deferred-sync Implementation Policy

This document defines the implementation and maintenance policy of this
repository. It covers the scheduled run, sourced components and plugins,
configuration, installer, documentation, versioning, and validation.

Three kinds of operational file live here, and their rules follow from how
they are used.

- The run: `exec/deferred-sync`, `lib/load`, `lib/before`, `lib/after`, and
  `lib/plugins/*`. These files form the unattended backup and synchronization
  job. The main executable may also be run manually.
- The configuration: `config/sync.conf` and `config/exclude.conf`. The copies
  in this repository are templates for a new installation. A standard system
  installation's configuration under `/etc/opt/deferred-sync` is persistent
  host-specific runtime state. A custom installation target's `config/` is
  redeployed by the installer and its persistence is not guaranteed.
- The installer: `install.sh`. It is an executable POSIX shell program run
  interactively to install, update, link, or uninstall deferred-sync.

This document stands on its own. It is the whole implementation policy of this
repository, and no rule here is completed by a document kept somewhere else. A
subject it does not cover is a gap in this document, to be filled here rather
than looked up elsewhere.

## 0. Governing Principle

**Simplicity is robustness.**

This is the governing principle for every rule below. It does not authorize
dropping required behavior, compatibility, security, safety, documentation, or
validation. It requires satisfying those requirements with no more complexity
than the actual problem justifies.

Complexity is itself a source of failure, compatibility risk, operational risk,
security risk, and maintenance cost. Do not add a branch, state variable,
helper, abstraction, dependency, network boundary, retry, fallback, validation,
configuration state, or framework unless the specification requires it or it
addresses a realistic failure mode with meaningful consequence.

Do not re-check a condition already guaranteed by a preceding successful
operation or an established invariant. Do not create a layer merely to resemble
a possible future architecture.

When two designs satisfy the same requirements, choose the one with less
control flow, less state, fewer dependencies, fewer side effects, fewer moving
parts, and fewer operational assumptions. Simplicity is judged by the number of
necessary concepts and behaviors, not by line count alone.

**Write in natural English.**

All English text must follow standard English grammar, usage, and idiom.
Write clear, natural sentences that readers can understand without relying
on conventions or shorthand specific to programmers. Use technical terms
where necessary, but avoid unnatural phrasing, unnecessary metaphors,
personification, and excessive abbreviation.

Do not use semicolons in prose. Use separate sentences or restructure the
sentence instead. Semicolons are permitted only when required by programming
language syntax, machine-readable formats, or other unavoidable requirements,
such as preserving a verbatim quotation. Stylistic preference alone does not
justify their use.

This principle applies to all English text, including source code comments,
docstrings, help text, diagnostic messages, log messages, documentation,
commit messages, pull request titles and descriptions, and version histories.

## 1. About This Document

### 1.1 Decision Priorities

When requirements compete, make the design decision in this order:

1. **Compatibility**
2. **Safety**
3. **Efficiency**

This is a priority order, not an equally weighted checklist.

**Compatibility** means preserving normal and intended observable behavior
and keeping the supported execution environments working. In this repository
that includes the warn-and-continue execution model, the sourced-plugin
contract, plugin execution semantics and ordering, configuration keys and
their meanings, configured plugin names, return-status semantics, and the
documented POSIX shell compatibility target.

Compatibility does not mean preserving whatever the current implementation
happens to do. A clear bug, regression, unintended side effect, or broken
behavior is not preserved merely because it already exists.

**Safety** comes after Compatibility and before Efficiency. In this repository
it includes keeping destructive operations inside their intended targets,
treating a missing mount or destination as a missing prerequisite rather than
silently creating it, limiting privileged operations, protecting credentials,
and avoiding unsafe continuation.

**Efficiency** means avoiding unnecessary processing, process creation, I/O,
network access, and resource consumption. Efficiency does not justify
weakening Compatibility or Safety.

Changes to supported environments, support floors, repository release
versions, deliberate retirement of an established interface, and
repository-wide design policy are maintainer decisions.

### 1.2 Wording Strength

Use `must`, `always`, and `never` only for invariants that admit no reasonable
exception. Express preferences and situational decisions with `prefer`,
`should`, or other qualified wording.

Do not apply a rule literally where doing so would defeat the repository's
stated purpose, intended behavior, compatibility, safety, or approved change
scope.

Where the applicable specifications and policy leave a legitimate choice
open, an explicit maintainer decision governs that choice. General
conventions do not override it.

This is not a formal MUST/SHOULD/MAY taxonomy.

### 1.3 Change Discipline for Established Infrastructure

Finding a possible safety, compatibility, maintainability, cleanup, or
refactoring improvement does not by itself authorize an implementation
change.

Documentation work, policy work, review, diagnostics, cleanup, or another
task whose stated scope does not include an implementation change must not
expand into one merely because an improvement opportunity is discovered.

A safety-motivated change is not automatically justified by Safety having
priority over Efficiency. Added complexity can itself create new failure
modes, compatibility risk, operational risk, and maintenance cost. Evaluate
the proposed change as a whole.

Before changing established behavior, weigh the probability and impact of the
failure being prevented against the added complexity, new failure modes,
compatibility risk, operational cost, maintenance cost, and rollback cost.

Behavior that has operated reliably over time is evidence and has value of
its own. Do not refactor established infrastructure merely because another
design appears cleaner, more modern, or more defensive.

Error handling should be proportional to the operational consequence of the
failure. A possible failure mode alone does not justify additional control
flow. Prefer the simplest implementation that preserves intended behavior and
handles failures that can cause incorrect results, unsafe continuation, data
loss, or a false success for the operation that matters.

An implementation change is made only when that change has been explicitly
chosen as part of the work being performed. Before deployment, validate it in
the supported and representative environments affected by the change. A
successful check in one convenient environment is not sufficient evidence for
a change whose compatibility risk extends to other supported environments.

### 1.4 Documentation Roles and Sources of Truth

A concrete specification has exactly one authoritative home appropriate to the
responsibility that owns it. Other documents may link to or summarize that
specification for navigation, but they do not create a competing normative
copy.

The documentation structure of this repository is:

- `doc/POLICY.md` records the repository-wide implementation and maintenance
  policy.
- `doc/FEATURES.md` is the detailed user-facing behavior and capability
  reference.
- `README.md` provides the project overview, installation instructions, basic
  configuration, supported environments, usage, and directory structure.
- `doc/VERSIONS` records release-level history.
- A component header records the local interface and operational contract
  needed to understand or operate that component.
- `config/sync.conf` is the configuration template used for a new
  installation. A standard system installation's deployed configuration under
  `/etc/opt/deferred-sync` is persistent host-specific runtime state.

The implementation is the primary evidence of what currently happens. It is
not, by itself, proof that the current behavior is the intended specification.

When implementation and documentation disagree, compare the implementation,
documented interface, component header, history, existing design, and
maintenance intent. If the implementation contains a regression, do not adopt
that regression as the specification merely because it is present in the
current code.

## 2. What a Run Is

deferred-sync is primarily designed for unattended scheduled backup,
synchronization, inspection, dump, and maintenance work. A system-wide run
normally has the privileges required for those operations. The main executable
may also be invoked manually.

The exact schedule is deployment configuration, not an implementation-policy
invariant. The repository supplies both a `cron.daily` wrapper and a
`cron.d` sample with an explicit schedule.

The run performs operations that can change or remove data, including
`rsync --delete`, retention cleanup, database and repository dumps, remote
synchronization, and optional system maintenance.

Three operational requirements follow.

- **Establish the run before operational work starts.** `setup()` owns the
  run-level hard-stop preconditions. If required configuration cannot be read
  or `JOBLOG` cannot be made usable, the operational run does not start.
- **Once established, run to completion.** After `setup()` returns
  successfully, failure of a hook, phase, plugin, configured item, external
  command, remote host, database, repository, backup operation, or reporting
  operation must not deliberately terminate the parent run or suppress later
  scheduled work merely because that unit failed.
- **Leave enough information to diagnose the run later.** The job is normally
  unattended, so its log must identify phases, failures, return statuses, and
  useful timing information.

Safety does not create a second run-level fail-fast boundary after setup. If
continuing the current logical operation would be invalid, inconsistent,
destructive, or unsafe, stop the smallest affected logical unit, report the
condition as required, and return a non-zero status to its caller. The caller
then continues with later work according to the run contract. A local
prerequisite failure may therefore stop a plugin or sub-operation, but it must
not be promoted into deliberate termination of the already established parent
run.

## 3. The Contract Between the Core and a Plugin

### 3.1 Sourced, Not Executed

A plugin is sourced into the shell that runs the whole job. It shares the
caller's shell environment instead of running as a separate process.
`lib/plugins/*` and `lib/*` are
therefore not executable, and carry `#!/bin/sh` to name the language they are
written in rather than to be run.

- **Never terminate the parent job with `exit` from a sourced component.**
  Normal completion of a sourced plugin or hook returns to its caller.
  An `exit` used inside a subshell only to terminate that subshell is
  allowed because it does not terminate the parent job.
  The same rule applies to configured `STARTSCRIPT` and `ENDSCRIPT` hook files,
  including hooks kept outside this repository. A supported sourced hook
  communicates failure by returning a status. It does not terminate the parent
  shell with `exit`.
- **Confine a change of the working directory to a subshell.** A bare `cd`
  leaks into every plugin sourced afterwards, which is why
  `31_dump_postgresql` wraps its dump in `( ... )`.
- **Do not depend on a scratch value another component left behind.** POSIX
  `sh` has no `local`, so every name a plugin sets is visible to the next one.
  A plugin does not read or rely on a working variable it did not itself set.
  When a real collision with a caller's variable is identified, give the
  affected name a component-specific name, as `20_system_upgrade` does with
  `YUM_FAILED` because `FAILED` belonged to its caller. This does not require
  renaming every short working variable across the repository merely because
  a collision is theoretically possible.
- **Depend only on the core.** `SCRIPT_HOME`, `JOBLOG`, `DATE`, and the keys
  of `sync.conf` are the interface. A variable another plugin happened to set
  is not, and a plugin must not be made to work by placing it after another
  one in the order.
- **Use a default only when it is safe and behavior-preserving.** A new
  configuration value uses a default when that default preserves the
  established behavior of a deployed configuration that does not contain
  the new key. When no safe default exists, the component does not invent
  one: it reports the missing prerequisite and returns status `3`.
- The same rules bind `lib/before` and `lib/after`. They are sourced too.

### 3.2 Warn and Continue

The warn-and-continue contract is a run-level invariant once `setup()` has
returned successfully. It is not merely a preference for individual plugins,
and it does not mean that every branch which performs no work is a warning.

The result of a unit of work, whether that unit can continue, whether the
parent run continues, and whether the condition is reported are separate
decisions. After setup, a failed or unsafe unit may stop its own operation and
return a non-zero status, but ordinary error handling must return control to
the caller so that later scheduled work can still be attempted.

There is no second run-level fail-fast boundary after setup. A previous failure
is not by itself a reason to skip a later phase or plugin. Safety or a missing
local prerequisite may stop the smallest affected logical unit. It must not be
used as a generic reason to terminate the established parent run.

- `exec/deferred-sync` runs `STARTSCRIPT`, then the plugin loader, then
  `ENDSCRIPT`. A non-zero status from any of them is reported as `[WARN]` and
  the next phase starts regardless.
- A configured `STARTSCRIPT` or `ENDSCRIPT` that is not a readable regular
  file is not sourced. `exec/deferred-sync` reports a `[WARN]` and continues
  to the next phase. Because no hook was invoked, no hook return status is
  synthesized. A hook that cannot be sourced must never be executed with `.`
  in a way that can terminate the parent shell.
- `lib/load` sources each enabled plugin in turn, reports a non-zero status as
  `[WARN]`, keeps the **first** non-zero status in `FAILED_STATUS`, and
  returns it once every plugin has run.
- A normal task failure does not abort the remaining independent work.
  A component that detects a condition making its own operation invalid,
  inconsistent, destructive, or unsafe stops that operation and returns a
  non-zero status. That return ends the affected unit, not the parent run.
  `lib/load` continues with later selected plugins, and `exec/deferred-sync`
  continues with later phases.
- A prior plugin failure does not become a prerequisite failure for later
  plugins merely because the plugins have an operational order. Dump,
  backup, transfer, reporting, and maintenance plugins are still attempted in
  their configured order when their own prerequisites can be evaluated.
- The first status is kept rather than the last because the first failure is
  usually the cause and the rest are its consequences.
- Reporting and inspection work may be done on a best-effort basis: failing
  to collect one piece of optional information does not stop collection of
  the rest, and a component is not required to aggregate every auxiliary
  command's status into its own return status.

### 3.3 Return Codes

| Code | Meaning | Typical case |
|:----:|:---|:---|
| **0** | Success | The operation completed |
| **1** | Command failure or resource missing | A command failed, a database is absent, a permission is refused |
| **2** | Network unreachable | A host does not answer, `ping` fails, SSH cannot connect |
| **3** | Local prerequisite missing | A directory or configuration is absent, the environment is not initialized |

- Codes `0` through `3` are the standard semantic status vocabulary used
  by the core and plugins.
- A wrapper around an external command may intentionally propagate that
  command's status instead. When it does, the component header documents
  that behavior and the loader still treats every non-zero result as a
  warning and continues with independent work.
- `11_server_alive_check` uses the conventional `127` status when its
  configured target does not exist or is not a regular file and `126`
  when it exists but is not executable, and otherwise propagates the
  status of the target it runs.
- The system-maintenance plugins may propagate the status of package
  commands they execute.
- A plugin that performs the same operation over a configured list
  continues through the list and returns a non-zero aggregate result
  rather than stopping at the first failed item.

### 3.4 Order

- A plugin file is named `NN_name`, and the numeric prefix defines the
  standard operational and data-flow order of the full plugin catalog, not an
  inter-plugin API dependency: information is gathered before the system is
  changed, dumps are written before the backup that copies them, and the
  local backup completes before it is pushed to a remote host. `BACKUPDIRS`
  in `config/sync.conf` lists `/home/mysqldump` and `/home/svndump`, so
  `30_dump_mysql` and `35_dump_svn` running after `70_incremental_backup`
  would back up yesterday's dump.
- When `LOAD_PLUGINS_ALL=true`, `lib/load` sources every plugin in filename
  order, so the numeric prefix is the order in which plugins run. When
  `LOAD_PLUGINS_ALL=false`, `lib/load` sources the plugins selected by
  `PLUGINS` in the order they are written there. The numeric prefix is not
  used to reorder that list. A selective deployed configuration lists its
  `PLUGINS` entries in the order that preserves the operational dependency
  the numeric prefix documents.
- A new plugin takes the number required by its operational and data-flow
  sequencing relative to the existing plugins. The existing bands
  are 09-15 for reporting, 20-25 for system upgrades, 30-35 for dumps, 70 for
  the local backup, and 80-85 for remote transfers. Leave gaps.
- `PLUGINS` entries are matched against the end of the file name, so
  `get_resources` selects `10_get_resources`. A plugin name is part of the
  deployed configuration interface. Renaming a plugin can break a host whose
  `PLUGINS` setting refers to that name, so a plugin is not renamed merely as
  a routine refactoring, and section 5.1 applies to the name as much as to a
  key.
- A `PLUGINS` selector must resolve to exactly one readable regular plugin
  file to be sourced. A selector matching no readable plugin, or matching
  more than one, is a local configuration prerequisite failure: `lib/load`
  reports it as `[WARN]`, sources none of the ambiguous candidates, keeps
  semantic status `3` as the first non-zero status if none is already set,
  and continues with the remaining selectors. Numeric-prefix omission in a
  selector remains supported.

### 3.5 Remote Transfer Preflight

- A remote synchronization plugin does not gate an rsync/SSH transfer on
  `ping` or another independent network/security probe. Network policy that
  governs a different protocol (such as ICMP) is not a condition for the
  transfer itself, and must not be used to block an otherwise valid
  rsync/SSH transfer.
- The transfer command itself is the authoritative result. A component that
  propagates an external command's status does not remap that status to a
  different semantic code merely because the underlying cause might be a
  network condition.

## 4. Safety

### 4.1 A Missing Prerequisite Is Not Something to Create

- A plugin checks that its target directory exists, and returns `3` when it
  does not. It does not create it, and it does not create a parent for it.
- This is the rule that keeps a failed mount from turning into a silent
  success. A backup written to a directory the plugin created itself lands on
  the root filesystem, reports `0`, and is discovered to be worthless on the
  day it is needed. The absent directory is the signal that the disk is not
  there. Erasing that signal is worse than skipping the run.
- The same holds for a configuration value that is empty. `31_dump_postgresql`
  returns `3` on an empty `PGDUMP` before it touches anything.
- A skip caused by the missing local prerequisite described in this section is
  reported once as `[WARN]`, naming what was missing. It is not reported as an
  error. This rule does not make every normal no-op or intentionally
  inapplicable operation warning-worthy.

### 4.2 Destructive Operations

- Every `rm` and every `--delete` is bounded by a pattern that cannot widen to
  the whole filesystem. `purge_expires` iterates `"$BACKUPTO"/*_backup_*` and
  compares a date parsed out of the name before removing anything. This
  documented candidate scope is not narrowed to a fixed-prefix pattern.
- Compute the target of a removal, then check it, then remove it. Do not let a
  glob that matched nothing, or an unset variable, reach `rm`.
- A failure to delete an expired backup directory is not converted into
  success: it is reported and stops that plugin's run before it reaches the
  rsync backup. `EXPIREDAYS` is a required value. An unset or empty value is
  a local prerequisite failure (status `3`) that skips both retention
  cleanup and the rsync backup, without redefining the value's accepted
  range for a non-empty configuration.
- Stopping an unsafe path inside one plugin is local failure containment, not a
  run-level abort. After the plugin returns its non-zero status, the loader
  continues with later selected plugins. Do not generalize a safety stop inside
  one plugin into termination of the parent run.
- An existing exclusion file is used through the established preprocessing
  path (stripping blank and comment-only lines before passing the rest to
  rsync) only when it is a readable regular file. An existing but unreadable
  exclusion file is a local prerequisite failure that skips the backup
  rather than running rsync without the intended exclusions.
- `DRY_RUN=true` controls the dry-run behavior of the rsync-based
  synchronization paths that explicitly add rsync's `--dry-run` option.
  It is not a repository-wide no-op switch and must not be described as a
  safety sandbox for every plugin or destructive operation. In
  particular, retention cleanup is not suppressed merely because
  `DRY_RUN=true`.
- A fixed path is safer than a configured one where the operation cannot be
  undone: `install.sh --uninstall` removes `/opt/deferred-sync` and refuses to
  follow a custom target, and `safe_symlink` aborts rather than replace a
  directory.
- `install.sh --uninstall` does not delete backup data. `/var/log/deferred-sync`,
  `/home/backup`, `/home/remote`, and a custom installation target are
  preserved. Uninstall does not gain a backup-data cleanup option.
- Do not claim atomic replacement or preservation of the previous
  successful artifact unless the implementation actually provides that
  guarantee. The current dump plugins do not provide a repository-wide
  last-known-good replacement guarantee, so this policy does not state
  one.

### 4.3 Repeated and Concurrent Runs

- Sequential repeatability is required: after one run has completed, running
  the same configured job again must not widen a destructive target or create
  accidental cumulative state merely because it is a rerun.
- Concurrent or overlapping runs are not a supported operating mode. This
  repository does not provide a lock, pidfile, `flock`, or another
  concurrency-control mechanism.
- Deployment and operations must prevent a second run from starting while a
  previous run is still active. This is an operational requirement, not an
  implementation guarantee of overlap safety.
- Do not test or document arbitrary overlapping execution as a supported
  capability unless concurrency control is deliberately introduced by a
  separately authorized implementation change.

### 4.4 Privilege

- The job runs as root, and that is not a licence to use it. A step that
  needs another identity asks for exactly that step, as `31_dump_postgresql`
  does with `sudo -u "$PG_USER"`.
- A standard system installation's deployed configuration under
  `/etc/opt/deferred-sync` is `0640` and owned by root, because it holds
  credentials. A plugin does not loosen a mode it did not set.

## 5. Configuration

The repository copies of `config/sync.conf` and `config/exclude.conf` are
templates for a new installation. A standard system installation's deployed
configuration under `/etc/opt/deferred-sync` is persistent host-specific
runtime state. An explicit custom installation target is a deployable tree
that the installer redeploys on each install. Persistence of an edited
`config/` under a custom target is not guaranteed.

A standard system installation preserves an existing deployed
configuration instead of replacing it on upgrade. New code must therefore
remain compatible with established configuration keys and value semantics.

### 5.1 A Key Is a Promise

`install.sh` never overwrites an existing `/etc/opt/deferred-sync/sync.conf`.
An upgraded host therefore keeps the file it has had for years, and the new
code must read it.

- Do not rename a key, do not repurpose one, and do not change what a value
  means. The host that would break is not visible from here.
- A new key is read as `${KEY:-default}`, with a default that keeps the
  existing behaviour for a host that has never heard of it.
  `SERVER_ALIVE_CHECK` is the pattern for a new key with a safe
  behavior-preserving default.
- A key that controls an optional sub-operation does not need a code default
  merely because one is possible: when the key's absence can safely disable
  just that sub-operation, the component skips the sub-operation with a
  `[WARN]` instead. `OLDKERNELS_COUNT` is this pattern: a new-host template
  may set it to `2`, but an existing deployed configuration without the key
  skips old-kernel cleanup rather than gaining an invented code default.
- A key whose absence cannot be given a safe default makes the plugin return
  `3` and say which key is missing.
- `config/sync.conf` in the repository is the template a new host starts from.
  Adding a key there does not deliver it to an existing host, so the code, not
  the template, is where the default lives.

### 5.2 `sync.conf` Is Code

It is sourced by a root shell. Whatever it contains, runs.

- Keep it to assignments and comments. A command substitution is used only
  where the value genuinely has to be resolved on the host, as
  `REMOTE_DIR=/home/remote/$(hostname)` does, and it stays cheap and
  incapable of failing destructively.
- `$HOSTNAME` is not set under POSIX `sh`. `$(hostname)` is why that line
  reads as it does.
- The section layout of the file follows the plugins, each under the plugin
  number and name that reads it, so that a key can be found from a log line.

### 5.3 Host-Specific Logic Does Not Live in `lib/`

- `install.sh` removes the target directory and redeploys `exec`, `config`,
  and `lib` on every install. Only `/etc/opt/deferred-sync` survives an
  upgrade. Anything edited under `lib/` is lost the next time the installer
  runs.
- `lib/before` and `lib/after` are therefore examples of the shape a hook
  takes, not a place to keep one. A host that needs its own pre- or post-run
  logic keeps that script outside the installation target and points
  `STARTSCRIPT` or `ENDSCRIPT` at it. That is why they are configuration keys
  and not fixed paths.
- The same reasoning applies to a plugin edited in place on a host. A local
  change belongs in this repository or in a file the installer does not touch.

### 5.4 Secrets

- The repository holds placeholders and nothing else: `your_username`,
  `your_password`, `remote_server_name_or_IP`, `your_email@example.com`. No
  real host name, account, address, or key is committed, whether it still
  works or not.
- The log is mailed off the host. Nothing that reaches `JOBLOG` may contain a
  credential, and a command that would echo one is redirected or replaced.
- Where a credential cannot be kept off the command line, the header says so
  and names the alternative, as `30_dump_mysql` does about `mysqldump` and
  `~/.my.cnf`. A known weakness that is written down can be judged. One that
  is not is a surprise.

## 6. Logging

- Project-generated diagnostic and status messages use `[INFO]`, `[WARN]`,
  and `[ERROR]`: `[INFO]` records useful normal progress, `[WARN]` records a
  failed or degraded operation that does not by itself stop independent later
  work, including a skip caused by an unmet local prerequisite, and `[ERROR]`
  records a condition that prevents the current logical operation from
  continuing. A normal no-op or intentionally inapplicable operation may be
  silent and is not `[WARN]` merely because it was skipped.
- Log severity and execution control are separate. `[ERROR]` may mean that the
  current logical operation cannot continue, but after setup it does not by
  itself authorize termination of the parent run. The failed unit returns its
  status and the continuation owner proceeds with later scheduled work.
- Do not emit a status line merely to prove that a normal branch was taken.
  Keep routine unattended output quiet enough that actionable `[WARN]` and
  `[ERROR]` lines remain visible.
- Job start and end boundary records may retain their existing `*** ...`
  form, and output emitted directly by an external command is not required
  to be rewritten with one of the three project prefixes.
- `[WARN]` and `[ERROR]` go to stderr, which `exec/deferred-sync` redirects
  into `JOBLOG` along with everything else during the main run phases.
  A failure in a post-run notification step that is not itself part of those
  phases may still reach stderr directly.
- A plugin announces itself when sourced and stamps that line with the time,
  and stamps the start of each long operation the same way:

```sh
start_message() {
    printf -- "[INFO] Loading: dump_mysql has been loaded at "
    date "+%Y/%m/%d %T"
}
```

- When a plugin treats an external command's status as its own result, report
  that status: `echo "[INFO] Return code is $RC"`. Reading a log that says
  only that a command ran tells you nothing about whether it succeeded. A
  best-effort reporting or diagnostic command is not required to log its
  status this way.
- Phase boundaries and long-running operations carry timestamps because
  deferred-sync normally runs unattended and the log is inspected later.
  The timestamp helps identify which operation was active when a host
  slowed down, filled storage, or was interrupted.
- Do not store a timestamp and reuse it. Call `date` where the line is
  printed.
- Name the plugin in its own messages, not the file's number. The number is an
  ordering device and may change. The name is what the operator configured.

## 7. File Headers

### 7.1 The Run

Every file that the job sources opens with a shebang, a bare `#`, and a title
line naming the file and what it does in one sentence:

```sh
#!/bin/sh
#
# 30_dump_mysql - A script to dump MySQL databases and compress the dump.
#
```

Below that come only the sections the file needs, each a `#` line ending in a
colon, with its content indented by three spaces:

- `Description:` where the title line is not enough.
- `Required environment variables:` names every required configuration or
  environment value the component reads, spelled exactly as
  `sync.conf` spells it where applicable, with a one-line meaning and an
  `Example:`. The header is the component's exact local contract for those
  inputs. If the code reads a required value and the header omits it, the
  component header is incomplete.
- `Outputs:` for a plugin whose product is what it prints.
- `Behavior:` where the order or the failure handling is the point, as in
  `lib/load`.
- `Supported systems:` where the file only applies to some.
- `Note:` for what the reader must know before running it: an assumption about
  authentication, a dependency, a known weakness.

No author, no licence line, and no version history. Those belong to the
repository, and repeating them in every plugin creates unnecessary copies to
keep consistent.

### 7.2 `install.sh`

`install.sh` is an executable POSIX shell program and carries a structured
user-facing header delimited by separator lines. Its header contains the
description, identifying information, usage, options, notes, and its own
version history. `usage()` prints that header.

The installer provides `-h` / `--help` and `-v` / `--version`, checks the
external commands required by its execution path, checks sudo only when
privileged operation is required, and uses the repository's
`[INFO]` / `[WARN]` / `[ERROR]` diagnostic convention.

These rules apply to individual source files that carry their own version
history. Repository release versions are governed separately.

- Source file versions use a two-level `major.minor` scheme.
- When incrementing `minor` would reach `10`, roll over instead: increment
  `major` by 1 and reset `minor` to `0` (for example `v0.9` -> `v1.0`,
  `v1.9` -> `v2.0`, `v2.9` -> `v3.0`).
- Do not continue `minor` past `9` as in standard semantic versioning
  (do not use `v1.10`, `v1.11`, ...).
- Raising `major` for a reason other than the rollover is a decision the
  maintainer makes, not one this document derives from the change.
- Removing or renaming an option, changing what an existing argument means,
  changing a default so that an unchanged invocation does something else, and
  changing how a path or a configuration value is resolved are all incompatible
  changes. Say so in the `Version History` entry, so that the number the change
  is released under can be chosen knowing that.

Its own version history uses `major.minor` independently of the repository
release version. A user-visible CLI, installation-behavior, safety, or
significant structural change may form a new installer release.
Documentation-only, comment-only, and formatting-only changes do not
require an installer version increment.

The installer version moves on a version-worthy change, and the calendar date
bounds how many versions may result: `install.sh` must not have more than one
version number for the same calendar date. This rule has no exception.

If another version-worthy change is made on a date already used by the newest
entry, do not create another version. Keep one version for that date and
rewrite the existing entry to describe the completed state, whether or not the
new change is related to the one already recorded. Separate commits, pull
requests, independent features, bug fixes, security fixes, compatibility
changes, breaking changes, or release units do not permit another version
number on the same date. Independence may decide pull request scope or bullet
grouping, but never overrides the one-version-per-calendar-day rule.

On a later date, follow-up work that completes, corrects, or hardens the same
newest release unit remains in that version even when it is made in another
commit or pull request. Update that entry's date to the date the unit reached
its current form and summarize the completed whole. A later-date change that is
independent of the newest entry starts a new version. If an independent
installer version has intervened, a later fix to an older change is a new
release unit.

Each entry's description is at most two lines, and a single line at or
under 80 columns is preferred whenever practical.

The first entry, at the lowest version `install.sh`'s own history reaches,
reads only `Initial release.` and nothing else.

### 7.3 Configuration Files

A configuration file opens with its own path, a sentence saying what it
configures, and a `# Syntax:` block stating how values are written. Sections
are separated by a `# ----------------------` rule and named after the plugin
that reads them.

## 8. Comments

A comment preserves a reason, constraint, non-obvious intent, or decision that
a later change could otherwise undo. Do not use comments merely to restate code
whose operation is already evident.

- This repository has the evidence. Release v26.07 carries five separate
  corrections of comments and headers that had drifted from the code they
  described: the exclude filter, the mail fallback, the credential note, the
  SVN dump description, and the cron schedule. Every one of them had been
  accurate when written.
- So: write the reason, not the behaviour. `# Use a dedicated name so the
  caller's FAILED is not overwritten` earns its line, because without it the
  next reader simplifies the name back and breaks the caller.
- Where a comment must describe behaviour — a header's `Required environment
  variables:` and `Note:` — it is checked against the code whenever that code
  changes. That check is part of the change, not a later tidy-up.
- English, imperative, and as short as the reason allows. No banner, no
  divider inside a function, no `Function to ...` preamble, and no comment
  that repeats the line below it.

Write English explanatory prose in clear, natural sentences. Do not replace a
sentence with a label and a colon, a status prefix such as `Implement:` or
`Incompatible:`, a symbol, or an unexplained abbreviation.

Apply this to English prose in comments, docstrings, documentation, version
histories, release notes, commit messages, and pull request descriptions.

This rule does not alter the established forms of headings, list labels,
tables, code, configuration syntax, machine-readable fields, literal
interface strings, or non-English content required by the repository's
purpose.

Wrap ordinary prose at approximately 80 columns where practical. Preserve
the logical structure of paragraphs, lists, and other document elements.
Do not break URLs, code, tables, identifiers, or other elements whose
structure requires a longer line.

Shared boilerplate must retain its common wording, line breaks, blank lines,
and formatting. Do not reformat it independently in individual repositories.
Its established common form takes precedence over the ordinary line-wrapping
guideline.

Do not rewrite historical entries or unrelated text merely to align their
style.

## 9. POSIX Shell

- Project-owned shell syntax, parameter expansion, function syntax, and
  shell-language behavior target POSIX `/bin/sh`. The README supports Solaris
  10 and RHEL 5, and `/bin/sh` is dash on Debian and Ubuntu. A construct that
  works because `/bin/sh` happens to be bash is a defect.
- No `local`, no arrays, no `[[ ... ]]`, no `function` keyword, no `source`, no
  process substitution, and no `echo -n`. Use `[ ... ]`, positional parameters
  or a space-separated string, `name()`, `.`, a temporary file or a pipeline,
  and `printf`.
- `set -e` is not used. The job's error handling is explicit status checking,
  and an implicit abort is exactly what section 3.2 forbids.
- Quote every expansion that is not deliberately being split. `$PLUGINS`,
  `$BACKUPDIRS`, `$MYSQL_DBS`, `$SVN_REPOS`, and `$OPTS` are unquoted on
  purpose, because word splitting is how a list configured as one string is
  read. Everything else is quoted.
- Branch on what the environment provides, not on what it is called: a file
  such as `/etc/debian_version`, or `command -v` for a program. Keep that
  detection in one place per question.
- POSIX shell compatibility does not mean that every external utility and
  every utility option used by every plugin must itself be specified by
  POSIX. An external command may be used when the required functionality
  depends on it. Optional commands are detected where they are used, and
  platform-specific functionality may have a narrower supported scope.
- The minimum operating-system versions listed in the README are
  compatibility and maintenance targets. The project is maintained for
  later releases as they appear. The `and later` wording does not claim
  that an unknown future release has already been tested. Changing a
  support floor is a maintainer decision. Individual plugins may support
  a narrower set of systems when their required capability is
  platform-specific.

## 10. Installer Policy

### 10.1 Installer

`install.sh` is an executable POSIX `/bin/sh` installer.

- Its structured header and `usage()` describe the same user-facing
  interface.
- `-h` / `--help` show help.
- `-v` / `--version` show the header information.
- Required external commands are checked before the path that needs them
  proceeds.
- Sudo is checked only when the selected operation requires privileged
  execution. A root process already has the privilege the standard
  installation path needs, so it performs those operations directly and
  does not invoke or require `sudo`. A non-root process performing the same
  privileged operation uses `sudo` and checks it first.
- The installer's file-copy option set matches the `cp(1)` implementation of
  the platform it runs on: GNU-style options on Linux, and on Solaris only
  the options Solaris `cp(1)` provides.
- A critical filesystem operation on the standard installation path (a
  copy, directory creation, ownership change, or permission change) is
  checked. The installer does not report installation as completed
  successfully once such an operation has failed.
- The established exit-status convention uses `0` for success, `1` for a
  general failure, `126` when a required command exists but is not
  executable, and `127` when a required command is unavailable.
- Uninstallation keeps its target fixed at `/opt/deferred-sync`. A custom
  installation target is not removed automatically.
- Existing persistent configuration under `/etc/opt/deferred-sync` is not
  overwritten during installation.
- The installer keeps its own `major.minor` version history independently
  of the repository release version.
- Each entry's description is at most two lines, and a single line at or
  under 80 columns is preferred whenever practical.
- The first entry, at the lowest version the installer's own history
  reaches, reads only `Initial release.` and nothing else.
- A documentation-only, comment-only, or formatting-only change does not
  increment the installer version.
- A helper owns the external-command prerequisites it directly uses. The
  standard header-extracting `usage()` calls `check_commands awk` immediately
  before invoking `awk`. A usage-only `awk` dependency is not carried in the
  install or uninstall command lists.
- Moving a usage-only `awk` prerequisite into `usage()` is prerequisite
  ownership normalization. By maintainer decision, that normalization alone
  does not increment the installer version or add a `Version History` entry.
- `check_sudo()` owns the `sudo` command prerequisite it directly uses and
  calls `check_commands sudo` immediately before invoking `sudo -v`.
- Adding `check_commands sudo` at the start of `check_sudo()` is prerequisite
  ownership normalization. By maintainer decision, that normalization alone
  does not increment the installer version or add a `Version History` entry.

## 11. Pull Requests and History

A pull request carries one coherent higher-level purpose, which may require
coordinated changes across several files or responsibilities.

Do not split one approved purpose mechanically by individual finding, file,
or review comment, and do not include unrelated cleanup, formatting, or
feature work.

Represent one coherent change as one commit and amend review corrections
instead of accumulating follow-up commits.

Rewriting the history of a branch under review requires an explicit
instruction from the maintainer. When such a rewrite is authorized, use
`--force-with-lease` and limit the operation to the branch under review.

Check the final branch against its base to remove abandoned intermediate
wording and work. Merge only with explicit maintainer approval.

- "Purpose" means the higher-level reason for the pull request, not an
  individual finding, issue, file, function, or review comment. Multiple
  findings from one cross-cutting investigation, maintenance task, defect
  class, migration, release preparation, or quality correction may belong
  to the same purpose.
- Consider semantic coherence, shared files, merge conflicts, duplicated
  validation, branch and pull-request management cost, and whether
  independent review, release, rollback, or acceptance is actually
  required.
- Changes with independent purposes are proposed separately. A single coherent
  pull request remains one commit.
- Conflict resolution does not add unrelated history to the branch.
- `doc/VERSIONS` records release-level changes, not a chronological list
  of every commit or review correction.

Unless explicitly instructed otherwise by the maintainer, an automated agent
must commit authorized changes to a work branch and submit them through a
pull request targeting the approved base branch.

An automated agent must not commit or push directly to `master` without
explicit instructions from the maintainer authorizing that operation.

Creating or updating a pull request does not authorize the agent to merge it
or enable auto-merge. Either action requires an explicit instruction from
the maintainer.

Authorization for one operation does not imply authorization for another.
These rules do not change a human maintainer's authority.

## 12. Versions and Documents

- The repository version is `<year>.<month>`, recorded in
  [`VERSIONS`](VERSIONS) and used for the Git tag. The Version History
  Guidelines at the foot of that file govern the entries. The established
  form of an existing history takes precedence over the ordinary two-line,
  80-column limit.
- The repository never carries more than one version for the same calendar
  date, whatever the independence of the changes released. A same-date
  change joins that day's single entry.
- Files of the run carry no version of their own. `doc/VERSIONS` is their
  history.
- `install.sh` keeps its own `major.minor` version history under the
  installer rules stated in this policy.
- The current Markdown documents are `README.md`, `doc/POLICY.md`,
  `doc/FEATURES.md`, and `doc/LICENSE.md`.
- `doc/COPYING`, `doc/COPYING.LESSER`, and `doc/VERSIONS` keep their
  current extensionless names. Existing public document paths are not
  renamed merely for formatting consistency.
- `.gitattributes` gives `diff=markdown` to `*.md`, so that a diff hunk header
  names the section it falls in. It is a diff aid and nothing more. No file is
  given `linguist-language`, and `doc/VERSIONS`, `doc/COPYING`, and
  `doc/COPYING.LESSER` are excluded.

## 13. Judging a Change

Validation is selected according to the files and behavior changed.

- A shell implementation change includes an applicable POSIX shell syntax
  check.
- A behavior change is checked against the behavior it changes.
- A destructive-path runtime check uses isolated temporary data,
  temporary destinations, and test configuration. Production backup or
  synchronization targets are not validation targets.
- `DRY_RUN=true` is used only for an operation whose implementation
  actually honors it. It is not treated as a whole-program sandbox.
- A documentation-only change does not require an unrelated runtime
  execution merely to satisfy a checklist.
- No new test framework is required merely because a change is made.
- This repository intentionally does not use GitHub Actions as its CI/CD platform.

Before accepting a change, ask whether it is the smallest coherent change that
serves its purpose, whether it alters behavior outside that purpose, whether it
adds an unnecessary dependency or side effect, whether it exposes private
information, and whether directly affected documentation remains correct.

Before it is proposed, a change answers these:

- Does it widen what the run can delete, overwrite, or send?
- Does it create something whose absence was the signal that a disk, a mount,
  or a service is missing?
- After `setup()` succeeds, can any changed failure path terminate the parent
  shell, return from the core before later phases run, break the plugin loop,
  or otherwise suppress later scheduled work? If so, the change violates the
  run contract unless it stops only the smallest affected logical unit and
  returns control to the continuation owner.
- Does it leave a variable or a working directory behind for the next plugin?
- Does it rename a configuration key, a plugin file, or a value's meaning that
  an installed host still uses?
- Does it put a credential, a real host name, or an account into the
  repository or into the log that is mailed?
- Is it safe when the same configured job runs again after the previous run
  has completed?
- Does the change preserve the operational assumption that a second run is
  not started while a previous run is still active, rather than silently
  introducing a dependency on overlapping execution?
- Does every key it reads appear in the file's header, spelled as `sync.conf`
  spells it?
- Which documents change with it: the file header, `doc/VERSIONS`, the
  README, `config/sync.conf`?

## 14. License

Follow the terms defined by [LICENSE](LICENSE.md), [COPYING](COPYING), and
[COPYING.LESSER](COPYING.LESSER).

Files of the run carry no licence header. The repository-wide terms cover
them. `install.sh` repeats the licence line in its header, so that a script
read on its own still states its terms.

Content adapted from an external article, answer, documentation example, source
file, dataset, or other third-party material credits its source and respects
the license or redistribution terms that apply to it.
