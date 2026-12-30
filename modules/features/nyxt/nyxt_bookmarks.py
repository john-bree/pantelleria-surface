"""Sync Nyxt bookmarks.lisp <-> Chrome/Vanadium Netscape-HTML bookmarks.

  nyxt-bookmarks import <export.html>   # merge phone/browser export into bookmarks.lisp
  nyxt-bookmarks export <out.html>      # render bookmarks.lisp as importable HTML
  nyxt-bookmarks managed <store.lisp> <out.json>  # Chromium ManagedBookmarks policy
  nyxt-bookmarks --self-test

Canonical store: /var/lib/syncthing/bookmarks/bookmarks.lisp — Nyxt's own
live file, pointed there by nyxt/config.lisp and synced to the phones.
Merge is upsert by URL (scheme/fragment ignored, like Nyxt's url-equal);
tags are unioned, folder names become tags. Deletions do NOT propagate.
"""

import html
import json
import os
import sys
from html.parser import HTMLParser
from urllib.parse import urlsplit
from datetime import datetime, timezone
from pathlib import Path

LISP = Path(
    os.environ.get("NYXT_BOOKMARKS_FILE", "/var/lib/syncthing/bookmarks/bookmarks.lisp")
)
# Chrome/Vanadium root folders carry no meaning as tags
ROOT_FOLDERS = {
    "bookmarks bar",
    "other bookmarks",
    "mobile bookmarks",
    "imported",
    "bookmarks",
    "speed dial",
}

# ---------- s-expression reader/writer for Nyxt's bookmark plists ----------


def sexp_tokens(s):
    i = 0
    while i < len(s):
        c = s[i]
        if c.isspace():
            i += 1
        elif c in "()":
            yield c
            i += 1
        elif c == '"':
            i += 1
            buf = []
            while i < len(s) and s[i] != '"':
                if s[i] == "\\":
                    i += 1
                buf.append(s[i])
                i += 1
            i += 1
            yield ("str", "".join(buf))
        else:
            j = i
            while j < len(s) and not s[j].isspace() and s[j] not in '()"':
                j += 1
            yield ("atom", s[i:j])
            i = j


def sexp_parse(s):
    stack = [[]]
    for tok in sexp_tokens(s):
        if tok == "(":
            stack.append([])
        elif tok == ")":
            top = stack.pop()
            stack[-1].append(top)
        else:
            stack[-1].append(tok[1] if tok[0] == "str" else tok)
    return stack[0]


def lisp_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def read_lisp(path):
    if not path.exists():
        return []
    entries = []
    for raw in sexp_parse(path.read_text())[0]:
        # raw is a flat plist: [":url", "https://...", ":title", "...", ...]
        d = {}
        for k, v in zip(raw[::2], raw[1::2]):
            if isinstance(k, tuple):  # atom token
                d[k[1]] = v
        if ":url" not in d:
            continue
        tags = d.get(":tags", [])
        entries.append(
            {
                "url": d[":url"],
                "title": d.get(":title", ""),
                "annotation": d.get(":annotation", ""),
                "date": d.get(":date", ""),
                "tags": [t[1] if isinstance(t, tuple) else t for t in tags],
            }
        )
    return entries


def write_lisp(path, entries):
    def iso_now():
        return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")

    lines = []
    for e in sorted(entries, key=lambda e: e["url"]):
        parts = [":url " + lisp_str(e["url"])]
        for slot in ("title", "annotation"):
            if e.get(slot):
                parts.append(f":{slot} " + lisp_str(e[slot]))
        parts.append(":date " + lisp_str(e.get("date") or iso_now()))
        if e.get("tags"):
            parts.append(
                ":tags (" + " ".join(lisp_str(t) for t in sorted(set(e["tags"]))) + ")"
            )
        lines.append("(" + " ".join(parts) + ")")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("(\n" + "\n".join(lines) + "\n)\n")


# ---------- Netscape HTML ----------


class BookmarkHTML(HTMLParser):
    def __init__(self):
        super().__init__()
        self.folders, self.pending, self.cur, self.in_h3, self.in_a = (
            [],
            None,
            None,
            False,
            False,
        )
        self.entries = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "h3":
            self.in_h3 = True
            self.pending = ""
        elif tag == "dl":
            self.folders.append(self.pending)
            self.pending = None
        elif tag == "a" and a.get("href"):
            self.cur = {
                "url": a["href"],
                "title": "",
                "tags": [
                    t.strip() for t in (a.get("tags") or "").split(",") if t.strip()
                ],
                "date": "",
            }
            if a.get("add_date"):
                try:
                    self.cur["date"] = datetime.fromtimestamp(
                        float(a["add_date"]), timezone.utc
                    ).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
                except ValueError:
                    pass
            for f in self.folders:
                if f and f.lower() not in ROOT_FOLDERS and f not in self.cur["tags"]:
                    self.cur["tags"].append(f)
            self.in_a = True

    def handle_endtag(self, tag):
        if tag == "h3":
            self.in_h3 = False
        elif tag == "dl" and self.folders:
            self.folders.pop()
        elif tag == "a" and self.cur:
            self.entries.append(self.cur)
            self.cur = None
            self.in_a = False

    def handle_data(self, data):
        if self.in_h3:
            self.pending = (self.pending or "") + data
        elif self.in_a and self.cur:
            self.cur["title"] += data


def parse_html(path):
    p = BookmarkHTML()
    p.feed(Path(path).read_text(errors="replace"))
    return [e for e in p.entries if urlsplit(e["url"]).scheme in ("http", "https")]


def group_by_first_tag(entries):
    groups = {}
    for e in entries:
        key = sorted(e["tags"])[0] if e["tags"] else ""
        groups.setdefault(key, []).append(e)
    return groups


def write_html(path, entries):
    def esc(s):
        return html.escape(s, quote=True)

    def unix(iso):
        try:
            return str(
                int(datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp())
            )
        except ValueError:
            return str(int(datetime.now(timezone.utc).timestamp()))

    def row(e):
        tags = ",".join(sorted(set(e["tags"])))
        return (
            f'    <DT><A HREF="{esc(e["url"])}" ADD_DATE="{unix(e["date"])}"'
            f' TAGS="{esc(tags)}">{esc(e["title"] or e["url"])}</A>\n'
        )

    groups = group_by_first_tag(entries)
    out = [
        "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n",
        '<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">\n',
        "<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n<DL><p>\n",
    ]
    for e in sorted(groups.get("", []), key=lambda e: e["url"]):
        out.append(row(e))
    for tag in sorted(k for k in groups if k):
        out.append(f"    <DT><H3>{esc(tag)}</H3>\n    <DL><p>\n")
        for e in sorted(groups[tag], key=lambda e: e["url"]):
            out.append(row(e))
        out.append("    </DL><p>\n")
    out.append("</DL><p>\n")
    Path(path).write_text("".join(out))


def managed_json(entries):
    """Chromium ManagedBookmarks policy document (policy-name -> value dict).

    Same grouping as write_html (first alphabetical tag -> folder, untagged at
    the root). Read-only in the browser; never writes the canonical store.
    """

    def item(e):
        return {"name": e["title"] or e["url"], "url": e["url"]}

    groups = group_by_first_tag(entries)
    out = [{"toplevel_name": "Nyxt"}]
    for e in sorted(groups.get("", []), key=lambda e: e["url"]):
        out.append(item(e))
    for tag in sorted(k for k in groups if k):
        out.append(
            {
                "name": tag,
                "children": [
                    item(e) for e in sorted(groups[tag], key=lambda e: e["url"])
                ],
            }
        )
    return {"ManagedBookmarks": out}


# ---------- merge ----------


def identity(url):
    u = urlsplit(url)
    return (u.netloc.lower(), u.path or "/", u.query)


def merge(entries, incoming):
    by_id = {identity(e["url"]): e for e in entries}
    added = updated = 0
    for inc in incoming:
        key = identity(inc["url"])
        if key in by_id:
            e = by_id[key]
            e["tags"] = sorted(set(e["tags"]) | set(inc.get("tags", [])))
            if inc.get("title"):
                e["title"] = inc["title"]
            if inc.get("date") and not e.get("date"):
                e["date"] = inc["date"]
            updated += 1
        else:
            by_id[key] = inc
            added += 1
    return list(by_id.values()), added, updated


# ---------- self-test ----------


def self_test():
    import tempfile

    sample = [
        {
            "url": "https://example.com/a?x=1",
            "title": 'Quirky "title" \\ slash',
            "annotation": "",
            "date": "2026-12-01T10:00:00.000000Z",
            "tags": ["dev", "tools"],
        },
        {
            "url": "https://example.com/b",
            "title": "Plain",
            "annotation": "",
            "date": "2026-12-02T10:00:00.000000Z",
            "tags": [],
        },
    ]
    with tempfile.TemporaryDirectory() as td:
        lp, hp = Path(td) / "b.lisp", Path(td) / "b.html"
        write_lisp(lp, sample)
        back = read_lisp(lp)
        assert back == sorted(sample, key=lambda e: e["url"]), "lisp round-trip"
        write_html(hp, sample)
        merged, added, _ = merge([], parse_html(hp))
        assert added == 2
        assert {identity(e["url"]): set(e["tags"]) for e in merged} == {
            identity(e["url"]): set(e["tags"]) for e in sample
        }, "html round-trip tags"
        # upsert: http vs https same host+path is one bookmark; tags union
        chrome = Path(td) / "chrome.html"
        chrome.write_text(
            "<!DOCTYPE NETSCAPE-Bookmark-file-1><DL><p>"
            "<DT><H3>Bookmarks bar</H3><DL><p>"
            "<DT><H3>Reading</H3><DL><p>"
            '<DT><A HREF="http://example.com/a?x=1" ADD_DATE="1700000000">New title</A>'
            "</DL><p></DL><p></DL><p>"
        )
        merged, added, updated = merge(sample, parse_html(chrome))
        assert (added, updated) == (0, 1), "scheme-insensitive upsert"
        e = next(e for e in merged if identity(e["url"]) == identity(sample[0]["url"]))
        assert e["title"] == "New title" and set(e["tags"]) == {
            "dev",
            "tools",
            "Reading",
        }
        # managed policy document: exact on-disk shape (dict wrapper, toplevel
        # root, untagged at root, first-tag subfolder). The merge above unioned
        # "Reading" into sample[0] and retitled it, so it sorts first.
        assert managed_json(sample) == {
            "ManagedBookmarks": [
                {"toplevel_name": "Nyxt"},
                {"name": "Plain", "url": "https://example.com/b"},
                {
                    "name": "Reading",
                    "children": [
                        {"name": "New title", "url": "https://example.com/a?x=1"}
                    ],
                },
            ]
        }
    print("self-test OK")


def main():
    if len(sys.argv) == 2 and sys.argv[1] == "--self-test":
        return self_test()
    if len(sys.argv) == 4 and sys.argv[1] == "managed":
        store, out = Path(sys.argv[2]), Path(sys.argv[3])
        entries = read_lisp(store)
        # Atomic replace: a truncated drop-in would be silently dropped by
        # Chromium's policy loader.
        tmp = out.with_suffix(".tmp")
        tmp.write_text(json.dumps(managed_json(entries), ensure_ascii=False, indent=2))
        os.replace(tmp, out)
        print(f"{len(entries)} bookmarks -> {out}")
        return
    if len(sys.argv) != 3 or sys.argv[1] not in ("import", "export"):
        sys.exit(__doc__)
    verb, path = sys.argv[1], sys.argv[2]
    if verb == "import":
        entries, added, updated = merge(read_lisp(LISP), parse_html(path))
        write_lisp(LISP, entries)
        print(f"{added} added, {updated} updated -> {LISP}")
    else:
        entries = read_lisp(LISP)
        write_html(path, entries)
        print(f"{len(entries)} bookmarks -> {path}")


if __name__ == "__main__":
    main()
