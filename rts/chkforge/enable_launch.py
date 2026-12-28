# SPDX-License-Identifier: MIT
"""Enable opening a lorewars copy via ChkForge's own MainWindow::open_map.

Run once against a pinned, user-owned ChkForge checkout before building it.
Only writes the two source files in that checkout after checking both inputs.
"""
import argparse
from pathlib import Path
from import_layout import FORGE, git


def apply(root):
    if git(root, "rev-parse", "HEAD") != FORGE:
        raise ValueError("Expected ChkForge " + FORGE)
    header = root / "ChkForge/mainwindow.h"
    app = root / "ChkForge/main.cpp"
    if b"openLorewarsMap" in header.read_bytes() and b"--lorewars-edit" in app.read_bytes():
        return
    if git(root, "status", "--porcelain", "--", "ChkForge/mainwindow.h", "ChkForge/main.cpp"):
        raise ValueError("Local edits found. Use an unmodified checkout.")
    edits = []
    for target, marker, addition in [
        (header, b"~MainWindow();", """
  bool openLorewarsMap(const QString& path) {
    if (!path.endsWith(QStringLiteral(".chk"), Qt::CaseInsensitive)) return false;
    return open_map(std::filesystem::path(path.toStdWString()));
  }"""),
        (app, b"w.showMaximized();", """
  const QStringList lwArgs = QCoreApplication::arguments();
  if (lwArgs.size() == 3 && lwArgs.at(1) == QStringLiteral("--lorewars-edit")) {
    if (!w.openLorewarsMap(lwArgs.at(2))) return 2;
  }""")]:
        src = target.read_bytes()
        if src.count(marker) != 1:
            raise ValueError("Cannot locate integration point in " + target.name)
        newline = "\r\n" if b"\r\n" in src else "\n"
        edits.append((target, src.replace(marker, marker + addition.replace("\n", newline).encode())))
    for path, content in edits:
        path.write_bytes(content)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("checkout", type=Path)
    apply(parser.parse_args().checkout)
