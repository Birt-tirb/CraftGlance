"""Build a standalone installable addon archive from the repository root."""

from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile


def build(root: Path) -> Path:
    addon = root / "CraftGlance"
    toc = addon / "CraftGlance_Camelot.toc"
    lines = toc.read_text(encoding="utf-8").splitlines()
    version = next(line.split(": ", 1)[1] for line in lines if line.startswith("## Version: "))
    output = root / "dist" / f"CraftGlance-{version}.zip"
    files = [toc, *(addon / line for line in lines if line and not line.startswith("#"))]
    files.extend(root / name for name in ("LICENSE", "README.md", "TESTING.md"))
    entries = [f"CraftGlance/{file.name}" for file in files]
    if len(set(entries)) != len(entries):
        raise ValueError("Duplicate addon archive entry")

    # Stage on the destination volume so the final replacement is atomic.
    output.parent.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as directory:
        staged = Path(directory) / output.name
        with ZipFile(staged, "w", compression=ZIP_DEFLATED) as archive:
            for file, entry in zip(files, entries):
                archive.write(file, entry)
        with ZipFile(staged) as archive:
            if archive.namelist() != entries:
                raise ValueError("Unexpected addon archive contents")
            for file, entry in zip(files, entries):
                if archive.read(entry) != file.read_bytes():
                    raise ValueError(f"Archive differs from source for {entry}")
        staged.replace(output)
    return output


if __name__ == "__main__":
    print(build(Path(__file__).resolve().parent))
