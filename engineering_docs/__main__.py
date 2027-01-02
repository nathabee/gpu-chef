"""CLI: python -m engineering_docs {validate,generate,check}."""
import argparse
from pathlib import Path
import sys
from .loader import load
from .validator import validate
from .generator import build_views, sync_views


def main(argv=None):
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command",choices=("validate","generate","check"))
    parser.add_argument("--source",type=Path,default=Path("engineering"))
    parser.add_argument("--output",type=Path,default=Path("docs/engineering"))
    args=parser.parse_args(argv)
    try:
        # Keep generated views outside the authoritative data directory.
        source=args.source.resolve()
        output=args.output.resolve()
        if args.command!="validate" and (output==source or source in output.parents or output in source.parents):
            raise ValueError("source and output directories must be separate")
        store=load(args.source)
        errors=validate(store)
        if errors:
            print("\n".join(errors),file=sys.stderr)
            return 1
        print(f"Validated {len(store.records)} records.")
        if args.command=="validate":
            return 0
        views=build_views(store)
        changed=sync_views(args.output,views,check=args.command=="check")
        if args.command=="check" and changed:
            print("Generated documentation is missing or outdated:\n"+"\n".join(changed),file=sys.stderr)
            return 1
        print(f"{len(views)} Markdown views; {len(changed)} changed/stale files.")
        return 0
    except (ValueError,OSError) as exc:
        print(f"Error: {exc}",file=sys.stderr)
        return 1


if __name__=="__main__":
    raise SystemExit(main())
