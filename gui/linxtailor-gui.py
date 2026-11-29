#!/usr/bin/python3
"""Fenêtre de LinXtailor (GTK 3 + WebKitGTK).

Affiche l'interface (http://localhost:5173) dans une vraie fenêtre d'application,
sans navigateur. Le lanceur « linxtailor » démarre l'agent avant d'ouvrir cette
fenêtre, et l'arrête quand elle est fermée.

  linxtailor-gui.py           ouvre la fenêtre
  linxtailor-gui.py --check   vérifie que GTK et WebKitGTK sont disponibles
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
try:
    gi.require_version("WebKit2", "4.1")
except ValueError:  # Ubuntu 22.04 sans le paquet 4.1
    gi.require_version("WebKit2", "4.0")
from gi.repository import Gio, GLib, Gtk, WebKit2  # noqa: E402

APP_ID = "io.github.joss943.LinXtailor"
UI = os.environ.get("LINXTAILOR_UI", "http://localhost:5173/")
LOCAL = ("http://localhost:5173", "http://127.0.0.1:5173")


def downloads_dir() -> Path:
    d = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_DOWNLOAD)
    return Path(d) if d else Path.home()


def unique_path(folder: Path, name: str) -> Path:
    name = Path(name or "linxtailor-profil.json").name
    path, stem, suffix, n = folder / name, Path(name).stem, Path(name).suffix, 1
    while path.exists():
        path = folder / f"{stem} ({n}){suffix}"
        n += 1
    return path


class Window(Gtk.ApplicationWindow):
    def __init__(self, app: Gtk.Application) -> None:
        super().__init__(application=app, title="LinXtailor")
        self.set_default_size(1200, 840)
        self.set_icon_name(APP_ID)

        header = Gtk.HeaderBar(title="LinXtailor", subtitle="Votre bureau Linux, taillé pour vous")
        header.set_show_close_button(True)
        self.set_titlebar(header)

        context = WebKit2.WebContext.get_default()
        context.connect("download-started", self.on_download)
        self.view = WebKit2.WebView.new_with_context(context)
        settings = self.view.get_settings()
        settings.set_javascript_can_access_clipboard(True)
        settings.set_enable_developer_extras(bool(os.environ.get("LINXTAILOR_DEBUG")))
        self.view.connect("decide-policy", self.on_policy)
        self.view.connect("load-failed", self.on_load_failed)
        self.add(self.view)
        self.view.load_uri(UI)

        # Message affiché après un export de profil.
        self.status = Gtk.Label(xalign=0)
        self.status.set_margin_start(12)
        header.pack_end(self.status)

    def on_policy(self, _view, decision, kind) -> bool:
        """Les liens vers l'extérieur s'ouvrent dans le navigateur, pas dans la fenêtre."""
        if kind not in (WebKit2.PolicyDecisionType.NAVIGATION_ACTION,
                        WebKit2.PolicyDecisionType.NEW_WINDOW_ACTION):
            return False
        uri = decision.get_navigation_action().get_request().get_uri()
        if uri.startswith(LOCAL) or uri.startswith(("blob:", "data:", "about:")):
            return False
        decision.ignore()
        Gio.AppInfo.launch_default_for_uri(uri, None)
        return True

    def on_download(self, _context, download) -> None:
        def destination(dl, suggested: str) -> bool:
            path = unique_path(downloads_dir(), suggested)
            dl.set_destination(GLib.filename_to_uri(str(path), None))
            dl.connect("finished", lambda *_: self.status.set_text(f"Enregistré dans {path}"))
            return True

        download.connect("decide-destination", destination)

    def on_load_failed(self, view, _event, uri, error) -> bool:
        view.load_html(
            "<html><body style='font-family:sans-serif;padding:3em'>"
            "<h1>LinXtailor ne répond pas</h1>"
            "<p>L'interface n'a pas pu être chargée. Fermez cette fenêtre et relancez LinXtailor "
            "depuis le menu des applications.</p>"
            f"<p style='color:#555'>{GLib.markup_escape_text(error.message)}</p></body></html>",
            "about:blank",
        )
        return True


class App(Gtk.Application):
    def __init__(self) -> None:
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.FLAGS_NONE)

    def do_activate(self) -> None:
        windows = self.get_windows()
        if windows:  # déjà ouverte : on la remet au premier plan
            windows[0].present()
            return
        win = Window(self)
        win.show_all()
        win.present()


def main() -> int:
    if "--check" in sys.argv:
        print(f"GTK {Gtk.get_major_version()}.{Gtk.get_minor_version()}, "
              f"WebKitGTK {WebKit2.get_major_version()}.{WebKit2.get_minor_version()}")
        return 0
    GLib.set_prgname(APP_ID)  # associe la fenêtre au fichier .desktop (X11)
    GLib.set_application_name("LinXtailor")
    return App().run([sys.argv[0]])


if __name__ == "__main__":
    sys.exit(main())
