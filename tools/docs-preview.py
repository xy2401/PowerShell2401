import argparse
import hashlib
import io
import json
import shutil
import subprocess
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock


PROJECT_ROOT = Path(__file__).resolve().parents[1]
DOCS_ROOT = PROJECT_ROOT / "docs"
FUNCTIONS_ROOT = PROJECT_ROOT / "functions"
RENDERER_SOURCE = PROJECT_ROOT / "lib" / "Documentation.psm1"
INDEX_MARKER = b"<!-- pw2401-docs-preview -->"

RENDER_COMMAND = """
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Import-Module ./lib/Documentation.psm1 -ErrorAction Stop
$documentation = Get-PwDocumentationPages -ProjectRoot (Get-Location).Path
[Console]::Write((ConvertTo-Json -InputObject $documentation.Pages -Compress))
"""


def source_revision():
    digest = hashlib.sha256()
    sources = [
        RENDERER_SOURCE,
        DOCS_ROOT / "standalone.md",
        *sorted(FUNCTIONS_ROOT.glob("*.ps1")),
        *sorted((DOCS_ROOT / "standalone").glob("*.md")),
    ]
    for source in sources:
        digest.update(source.relative_to(PROJECT_ROOT).as_posix().encode("utf-8"))
        digest.update(b"\0")
        digest.update(hashlib.sha256(source.read_bytes()).digest())
    # The sidebar links only pages with matching standalone scripts.
    for script in sorted((PROJECT_ROOT / "standalone").glob("*.ps1")):
        digest.update(script.name.encode("utf-8"))
        digest.update(b"\0")
    return digest.hexdigest()


class DocumentationPages:
    def __init__(self):
        self.lock = Lock()
        self.snapshot = None

    def get(self):
        # Search loads many pages concurrently. Render one coherent set per revision.
        with self.lock:
            for _ in range(2):
                revision = source_revision()
                if self.snapshot and self.snapshot[0] == revision:
                    return self.snapshot

                rendered = subprocess.run(
                    ["pwsh", "-NoProfile", "-NonInteractive", "-Command", RENDER_COMMAND],
                    cwd=PROJECT_ROOT,
                    capture_output=True,
                    check=True,
                    timeout=15,
                ).stdout
                pages = {
                    path: markdown.encode("utf-8")
                    for path, markdown in json.loads(rendered).items()
                }
                if source_revision() == revision:
                    self.snapshot = revision, pages
                    return self.snapshot

            raise RuntimeError("Command sources changed during rendering; request the page again")


class DocsPreviewHandler(SimpleHTTPRequestHandler):
    documentation = DocumentationPages()

    def send_head(self):
        route = self.path.partition("?")[0]
        is_index = route in ("/", "/index.html")
        is_command = route.startswith("/commands/") and route.endswith(".md")
        if not (is_index or is_command or route in ("/README.md", "/_sidebar.md")):
            return super().send_head()

        try:
            revision, pages = self.documentation.get()
        except subprocess.CalledProcessError as error:
            self.log_error("%s", error.stderr.decode("utf-8", errors="replace").strip())
            self.send_error(500, "Could not render command documentation")
            return None
        except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired) as error:
            self.log_error("%s", error)
            self.send_error(500, "Could not render command documentation")
            return None

        if is_index:
            # Docsify's search cache is keyed separately from the HTTP cache.
            index = (DOCS_ROOT / "index.html").read_bytes()
            search_revision = hashlib.sha256(revision.encode("ascii"))
            search_revision.update(index)
            namespace = f"powershell2401-live-{search_revision.hexdigest()[:16]}"
            settings = f'<script>window.pw2401SearchNamespace = "{namespace}";</script>'
            return self.send_content(index.replace(INDEX_MARKER, settings.encode("ascii"), 1), "text/html")

        page_path = route.removeprefix("/")
        content = pages.get(page_path)
        if content is None:
            self.send_error(404, "Command documentation not found")
            return None
        source = f"functions/{Path(page_path).stem}.ps1" if is_command else None
        return self.send_content(content, "text/markdown", source)

    def send_content(self, content, media_type, source=None):
        self.send_response(200)
        self.send_header("Content-Type", f"{media_type}; charset=utf-8")
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        if source:
            self.send_header("X-Pw2401-Docs-Source", source)
        self.end_headers()
        return io.BytesIO(content)


def main():
    parser = argparse.ArgumentParser(description="Run the local PowerShell2401 documentation preview.")
    parser.add_argument("--port", type=int, default=4174, help="Loopback port (default: 4174)")
    options = parser.parse_args()
    if shutil.which("pwsh") is None:
        parser.error("PowerShell 7 (pwsh) must be on PATH")

    handler = partial(DocsPreviewHandler, directory=DOCS_ROOT)
    with ThreadingHTTPServer(("127.0.0.1", options.port), handler) as server:
        print(f"Documentation preview: http://127.0.0.1:{server.server_port}/", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
