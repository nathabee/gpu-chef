# GPUChef Engineering Docs

This additive pilot implements structured engineering records and reproducible
Markdown views. It does not change the kernel, Nouveau, patches, existing logs,
packages or Build 004. Apply the patch from the GPUChef repository root.

## Run locally

Requires Python 3.10+ and Git; GNU Make is optional. On Ubuntu:

```bash
python3 -m venv ~/.venvs/gpuchef-engineering
source ~/.venvs/gpuchef-engineering/bin/activate
python -m pip install -r requirements-engineering.txt
python -m engineering_docs validate
python -m unittest discover -s tests/engineering_docs -v
python -m engineering_docs generate
python -m engineering_docs check
```

Open `docs/engineering/OVERVIEW.md` in your editor or on GitHub if committed.
Equivalent Make targets:

```bash
make -f Makefile.engineering validate test docs check
```

The patch contains source data, schemas, templates, engine, unit tests and CI,
not hand-maintained generated views. The generator creates the output directory.
Generate and optionally commit the Markdown after making source changes; CI
never pushes changes automatically. If generated views are tracked, commit all
generated changes, not just individual edited pages.

## Single source of truth

- `engineering/project.yaml`: authoritative project metadata.
- `engineering/<record category>/**/<ID>.yaml`: one authoritative record per ID.
- `engineering_docs/`: portable engine, JSON Schemas and Markdown templates.
- `docs/engineering/`: generated Markdown. **Never edit generated views.**
- Existing logs, source and measurements remain primary artifacts; reference
  them via evidence records rather than copying the logs into YAML.

Each record has a stable ID, type and title. Parent references use
`initiative`, `epic` or `story`. A test references requirements; a result
references a test and optionally a build. Other relationships are explicit
`links` entries containing `relation` and `target`. Reverse links and
summary statistics are derived automatically. Use the existing ID if a title
changes; supersede instead of deleting a referenced record. The schemas define
valid fields and status values.

Example workflow when discovering an error during a test:
1. Add a test-result YAML file with its test ID and evidence record ID.
2. Add a defect YAML file classified as an observed anomaly until confirmed.
3. Link the defect to the story, result or build using explicit relationships.
4. Add an investigation if the root cause is unknown.
5. Update work status, run validation, regenerate and review the diff.

Do not turn reported historic observations into formal PASS/FAIL without
appropriate material evidence. The included historical records are conversation
reconstructions, not an audit of the repository or original logs. Requirements
and tests have been seeded for selected stories; the coverage report highlights
the rest. A story may be done while verification remains undocumented.
All historic status fields and proposed ADRs are subject to review by the
project owner. No kernel module or BIOS-writing commands are executed here.

## Views

- OVERVIEW: initiative, epic and story hierarchy with work status.
- ROADMAP: unfinished stories and explicit dependencies.
- HISTORY: dated milestones.
- DEFECTS and INVESTIGATIONS: anomalies and research tasks.
- TRACEABILITY and COVERAGE: requirement-to-test-to-result relationships and gaps.
- TEST_REPORT: result scopes and historical scores; means are calculated.
- HARDWARE and BUILDS: inventory and immutable baseline metadata.
- DECISIONS and EVIDENCE: proposed ADRs and provenance.
- DEPENDENCIES: Mermaid diagram and explicit dependency links.
- records/: detail page for every record, with forward and reverse links.

The first version uses standard-library Markdown templates (string.Template)
and unittest, plus PyYAML and jsonschema. Jinja2, HTML dashboard, GitHub Projects
sync and AI integration are deferred; the data/engine boundary permits them
later. There is no database or web server.

For another project, keep the same record structure and run:
```bash
python -m engineering_docs generate --source path/to/engineering --output path/to/docs
```
Use source and output directories that are separate. The generator refuses to
overwrite hand-written Markdown and only removes stale files with its own
generated marker. The validator checks structure and references, not the truth
of hardware claims or the existence/integrity of externally stored evidence.
