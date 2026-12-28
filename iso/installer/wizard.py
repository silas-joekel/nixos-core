#!/usr/bin/env python3
"""Click-through GTK installer for the public NixOS ISO."""

from __future__ import annotations

import os
import shlex
import subprocess
import threading
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
from gi.repository import Gdk, GLib, Gtk


PUBLIC_MODULES = ("gnome", "common", "web-dev", "dev", "gaming", "virtualisation")
ANSWERS_PATH = Path("/tmp/nixos-installer-answers")
BACKEND = os.environ.get("INSTALL_BACKEND", "install-backend")
BITBUCKET_SSH_KEYS_URL = "https://bitbucket.org/account/settings/ssh-keys/"
PUBKEY_QR_PATH = Path("/tmp/installer-pubkey-qr.png")
BITBUCKET_QR_PATH = Path("/tmp/installer-bitbucket-qr.png")
DEFAULTS = {
    "OS_USER": "silas",
    "USER_PASS": "asdf",
    "HOSTNAME": "asdf",
    "GIT_EMAIL": "silas@joekel.info",
    "GIT_FULLNAME": "Silas Jökel",
    "GITHUB_USER": "silas-joekel",
    "DISK_PASS": "asdf",
}


def run_backend(args: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [BACKEND, *args],
        check=check,
        text=True,
        capture_output=True,
    )


def parse_kv(output: str) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in output.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            values[key] = value
    return values


def provider_base_url(provider: str) -> str:
    return {
        "GitHub": "github.com",
        "GitLab": "gitlab.com",
        "Bitbucket": "ssh.bitbucket.org",
    }[provider]


def write_qr(text: str, path: Path) -> None:
    subprocess.run(
        ["qrencode", "-o", str(path), "-s", "8", "-m", "2", "-l", "M", text],
        check=True,
    )


def qr_column(title: str, picture: Gtk.Picture) -> Gtk.Box:
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
    label = Gtk.Label(label=title, xalign=0)
    picture.set_size_request(220, 220)
    picture.set_can_shrink(False)
    picture.add_css_class("qr")
    box.append(label)
    box.append(picture)
    return box


class InstallerWizard(Gtk.Application):
    def __init__(self) -> None:
        super().__init__(application_id="org.nixos.InstallerWizard")
        self.state = {
            "OS_USER": DEFAULTS["OS_USER"],
            "USER_PASS": DEFAULTS["USER_PASS"],
            "HOSTNAME": DEFAULTS["HOSTNAME"],
            "PROVIDER": "GitHub",
            "GIT_USER": DEFAULTS["GITHUB_USER"],
            "GIT_EMAIL": DEFAULTS["GIT_EMAIL"],
            "GIT_FULLNAME": DEFAULTS["GIT_FULLNAME"],
            "DISK": "",
            "DISK_LABEL": "",
            "ENCRYPT": True,
            "DISK_PASS": DEFAULTS["DISK_PASS"],
            "MODULES": [],
            "REPO_STATUS": "missing",
        }
        self.page_index = 0
        self.auth_ok = False
        self.lookup_done = False
        self.install_running = False
        self.github_login_started = False
        self.network_online = False
        self.auth_poll_id = 0

    def do_activate(self) -> None:
        self.window = Gtk.ApplicationWindow(application=self, title="NixOS Installer")
        self.window.set_default_size(1100, 760)
        self.window.fullscreen()

        css = Gtk.CssProvider()
        css_path = Path(__file__).with_name("style.css")
        if css_path.exists():
            css.load_from_path(str(css_path))
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(),
                css,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
            )

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        root.add_css_class("wizard")
        self.window.set_child(root)

        self.step_label = Gtk.Label(xalign=0)
        self.step_label.add_css_class("subtitle")
        root.append(self.step_label)

        self.stack = Gtk.Stack()
        self.stack.set_vexpand(True)
        root.append(self.stack)

        self.pages = [
            ("Network", self.build_network_page),
            ("Machine", self.build_machine_page),
            ("Git", self.build_git_page),
            ("SSH key", self.build_ssh_page),
            ("Disk", self.build_disk_page),
            ("Modules", self.build_modules_page),
            ("Review", self.build_review_page),
            ("Progress", self.build_progress_page),
        ]
        for name, builder in self.pages:
            self.stack.add_named(builder(), name)

        nav = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        nav.set_halign(Gtk.Align.END)
        self.back_button = Gtk.Button(label="Back")
        self.back_button.connect("clicked", self.on_back)
        self.next_button = Gtk.Button(label="Next")
        self.next_button.add_css_class("suggested-action")
        self.next_button.connect("clicked", self.on_next)
        nav.append(self.back_button)
        nav.append(self.next_button)
        root.append(nav)
        self.window.set_default_widget(self.next_button)

        self.show_page(0)
        self.window.present()
        self.refresh_network()
        GLib.timeout_add_seconds(3, self.refresh_network_tick)

    def labeled_entry(self, label: str, value: str = "", password: bool = False) -> tuple[Gtk.Box, Gtk.Entry]:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        caption = Gtk.Label(label=label, xalign=0)
        entry = Gtk.PasswordEntry() if password else Gtk.Entry()
        if password:
            entry.set_show_peek_icon(True)
            entry.set_text(value)
        else:
            entry.set_text(value)
        box.append(caption)
        box.append(entry)
        return box, entry

    def page_shell(self, title: str, subtitle: str) -> tuple[Gtk.Box, Gtk.Box]:
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        heading = Gtk.Label(label=title, xalign=0)
        heading.add_css_class("title")
        detail = Gtk.Label(label=subtitle, xalign=0, wrap=True)
        detail.add_css_class("subtitle")
        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        card.add_css_class("card")
        page.append(heading)
        page.append(detail)
        page.append(card)
        return page, card

    def build_network_page(self) -> Gtk.Widget:
        page, card = self.page_shell(
            "Network",
            "The installer needs a network connection to reach Git and download packages.",
        )
        self.network_label = Gtk.Label(xalign=0)
        card.append(self.network_label)
        buttons = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        refresh = Gtk.Button(label="Check again")
        refresh.connect("clicked", lambda *_: self.refresh_network())
        setup = Gtk.Button(label="Open network settings")
        setup.connect("clicked", lambda *_: self.open_nmtui())
        buttons.append(refresh)
        buttons.append(setup)
        card.append(buttons)
        return page

    def build_machine_page(self) -> Gtk.Widget:
        page, card = self.page_shell(
            "Machine",
            "These values become the installed user and hostname. The hostname also names the private host repository.",
        )
        user_box, self.user_entry = self.labeled_entry("Username", self.state["OS_USER"])
        pass_box, self.user_pass_entry = self.labeled_entry("User password", self.state["USER_PASS"], password=True)
        host_box, self.host_entry = self.labeled_entry("Hostname", self.state["HOSTNAME"])
        card.append(user_box)
        card.append(pass_box)
        card.append(host_box)
        return page

    def build_git_page(self) -> Gtk.Widget:
        page, card = self.page_shell(
            "Git",
            "The private host repository is named nixos-config-<hostname>. Bitbucket needs the workspace name and an existing empty repository. Local keeps the repo on this machine and skips Git authentication.",
        )
        provider_label = Gtk.Label(label="Provider", xalign=0)
        provider_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        self.provider_buttons: dict[str, Gtk.CheckButton] = {}
        first_provider: Gtk.CheckButton | None = None
        for provider in ("GitHub", "GitLab", "Bitbucket", "Local"):
            button = Gtk.CheckButton(label=provider)
            if first_provider is None:
                first_provider = button
                button.set_active(True)
            else:
                button.set_group(first_provider)
            button.connect("toggled", self.on_provider_changed)
            self.provider_buttons[provider] = button
            provider_box.append(button)
        card.append(provider_label)
        card.append(provider_box)
        user_box, self.git_user_entry = self.labeled_entry("Account or Bitbucket workspace", self.state["GIT_USER"])
        self.git_user_box = user_box
        self.git_user_label = user_box.get_first_child()
        self.git_user_entry.connect("changed", lambda *_: self.update_repo_preview())
        email_box, self.git_email_entry = self.labeled_entry("Commit email", self.state["GIT_EMAIL"])
        name_box, self.git_name_entry = self.labeled_entry("Commit name", self.state["GIT_FULLNAME"])
        card.append(user_box)
        card.append(email_box)
        card.append(name_box)
        self.repo_preview = Gtk.Label(xalign=0, wrap=True)
        card.append(self.repo_preview)
        return page

    def build_ssh_page(self) -> Gtk.Widget:
        page, card = self.page_shell(
            "SSH key",
            "Scan the QR codes with a phone that is logged into the Git account, add the public key, then wait until authentication succeeds.",
        )
        self.ssh_status = Gtk.Label(xalign=0, wrap=True)
        card.append(self.ssh_status)
        self.qr_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=24)
        self.pubkey_qr = Gtk.Picture()
        self.bitbucket_qr = Gtk.Picture()
        self.pubkey_qr_box = qr_column("Public key", self.pubkey_qr)
        self.bitbucket_qr_box = qr_column("Bitbucket SSH keys", self.bitbucket_qr)
        self.qr_box.append(self.pubkey_qr_box)
        self.qr_box.append(self.bitbucket_qr_box)
        card.append(self.qr_box)
        self.pubkey_view = Gtk.TextView()
        self.pubkey_view.set_editable(False)
        self.pubkey_view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.pubkey_view.set_size_request(-1, 64)
        self.pubkey_view.add_css_class("mono")
        card.append(self.pubkey_view)
        self.fingerprint_label = Gtk.Label(xalign=0, wrap=True)
        self.fingerprint_label.add_css_class("mono")
        card.append(self.fingerprint_label)
        buttons = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        copy_button = Gtk.Button(label="Copy public key")
        copy_button.connect("clicked", self.copy_public_key)
        buttons.append(copy_button)
        self.github_button = Gtk.Button(label="Sign in with GitHub")
        self.github_button.connect("clicked", self.start_github_login)
        buttons.append(self.github_button)
        card.append(buttons)
        self.github_code = Gtk.Label(xalign=0, wrap=True)
        card.append(self.github_code)
        return page

    def build_disk_page(self) -> Gtk.Widget:
        page, card = self.page_shell(
            "Disk",
            "The selected disk will be erased. Encryption is optional and enabled by default. The list shows the disk model and the system already on the disk when that can be read.",
        )
        self.disk_dropdown = Gtk.DropDown.new_from_strings(["No disks found"])
        card.append(Gtk.Label(label="Target disk", xalign=0))
        card.append(self.disk_dropdown)
        self.disk_details = Gtk.Label(xalign=0, wrap=True)
        self.disk_details.add_css_class("mono")
        card.append(self.disk_details)
        self.disk_dropdown.connect("notify::selected", lambda *_: self.update_disk_details())
        refresh = Gtk.Button(label="Refresh disks")
        refresh.connect("clicked", lambda *_: self.refresh_disks())
        card.append(refresh)
        self.encrypt_switch = Gtk.CheckButton(label="Encrypt the disk with LUKS")
        self.encrypt_switch.set_active(True)
        self.encrypt_switch.connect("toggled", self.on_encrypt_toggled)
        card.append(self.encrypt_switch)
        pass_box, self.disk_pass_entry = self.labeled_entry("Disk password", self.state["DISK_PASS"], password=True)
        self.disk_pass_box = pass_box
        card.append(pass_box)
        return page

    def build_modules_page(self) -> Gtk.Widget:
        page, card = self.page_shell(
            "Modules",
            "core is always enabled. If this hostname already has a repository, the public modules from that repository start selected.",
        )
        self.module_status = Gtk.Label(xalign=0, wrap=True)
        card.append(self.module_status)
        self.module_checks: dict[str, Gtk.CheckButton] = {}
        for module in PUBLIC_MODULES:
            check = Gtk.CheckButton(label=module)
            self.module_checks[module] = check
            card.append(check)
        return page

    def build_review_page(self) -> Gtk.Widget:
        page, card = self.page_shell(
            "Review",
            "Confirm the answers. The selected disk will be erased when installation starts.",
        )
        self.review_label = Gtk.Label(xalign=0, wrap=True)
        self.review_label.add_css_class("mono")
        card.append(self.review_label)
        return page

    def build_progress_page(self) -> Gtk.Widget:
        page, card = self.page_shell(
            "Progress",
            "Installation is running. Leave this screen open until it finishes.",
        )
        self.progress_status = Gtk.Label(label="Waiting to start.", xalign=0)
        card.append(self.progress_status)
        scrolled = Gtk.ScrolledWindow()
        scrolled.set_vexpand(True)
        scrolled.set_min_content_height(360)
        self.log_view = Gtk.TextView()
        self.log_view.set_editable(False)
        self.log_view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.log_view.add_css_class("log")
        scrolled.set_child(self.log_view)
        card.append(scrolled)
        self.reboot_button = Gtk.Button(label="Reboot")
        self.reboot_button.set_sensitive(False)
        self.reboot_button.connect("clicked", lambda *_: subprocess.Popen(["systemctl", "reboot"]))
        card.append(self.reboot_button)
        return page

    def show_page(self, index: int) -> None:
        self.page_index = index
        name = self.pages[index][0]
        self.stack.set_visible_child_name(name)
        visible = self.visible_pages()
        step = visible.index(name) + 1
        self.step_label.set_text(f"Step {step} of {len(visible)}: {name}")
        self.back_button.set_sensitive(index > 0 and name != "Progress")
        if name == "Review":
            self.next_button.set_label("Install")
        elif name == "Progress":
            self.next_button.set_sensitive(False)
            self.next_button.set_label("Next")
        else:
            self.next_button.set_sensitive(True)
            self.next_button.set_label("Next")
        if name == "Git":
            self.update_repo_preview()
        if name == "SSH key":
            self.prepare_ssh_page()
        if name == "Disk":
            self.refresh_disks()
        if name == "Modules":
            self.prepare_modules_page()
        if name == "Review":
            self.refresh_review()

    def current_page(self) -> str:
        return self.pages[self.page_index][0]

    def visible_pages(self) -> list[str]:
        names = [name for name, _builder in self.pages]
        if self.state["PROVIDER"] == "Local":
            return [name for name in names if name != "SSH key"]
        return names

    def page_index_named(self, name: str) -> int:
        for index, (page_name, _builder) in enumerate(self.pages):
            if page_name == name:
                return index
        raise KeyError(name)

    def on_back(self, *_args) -> None:
        if self.current_page() == "Progress":
            return
        if self.current_page() == "Disk" and self.state["PROVIDER"] == "Local":
            self.show_page(self.page_index_named("Git"))
            return
        if self.page_index > 0:
            self.show_page(self.page_index - 1)

    def on_next(self, *_args) -> None:
        page = self.current_page()
        if page == "Network" and not self.network_online:
            self.network_label.set_text("Connect to the network before continuing.")
            return
        if page == "Machine" and not self.collect_machine():
            return
        if page == "Git" and not self.collect_git():
            return
        if page == "Git" and self.state["PROVIDER"] == "Local":
            self.show_page(self.page_index_named("Disk"))
            return
        if page == "SSH key" and not self.auth_ok:
            self.ssh_status.set_text("Wait until Git authentication succeeds.")
            return
        if page == "Disk" and not self.collect_disk():
            return
        if page == "Modules":
            if not self.lookup_done:
                self.module_status.set_text("Wait until the host repository lookup finishes.")
                return
            self.collect_modules()
        if page == "Review":
            self.start_install()
            return
        if self.page_index < len(self.pages) - 1:
            self.show_page(self.page_index + 1)

    def refresh_network(self) -> None:
        result = run_backend(["network-status"], check=False)
        self.network_online = result.returncode == 0
        if self.network_online:
            self.network_label.set_text("Online")
            self.network_label.set_css_classes(["status-ok"])
        else:
            self.network_label.set_text("Offline. Open network settings to connect.")
            self.network_label.set_css_classes(["status-bad"])

    def refresh_network_tick(self) -> bool:
        if self.current_page() == "Network" and not self.network_online:
            self.refresh_network()
        return True

    def open_nmtui(self) -> None:
        subprocess.Popen(["foot", "-e", "nmtui"])

    def collect_machine(self) -> bool:
        user = self.user_entry.get_text().strip() or DEFAULTS["OS_USER"]
        password = self.user_pass_entry.get_text() or DEFAULTS["USER_PASS"]
        hostname = self.host_entry.get_text().strip() or DEFAULTS["HOSTNAME"]
        if not hostname.replace("-", "").isalnum():
            self.host_entry.grab_focus()
            return False
        self.state["OS_USER"] = user
        self.state["USER_PASS"] = password
        if hostname != self.state["HOSTNAME"]:
            self.lookup_done = False
        self.state["HOSTNAME"] = hostname
        return True

    def selected_provider(self) -> str:
        for provider, button in self.provider_buttons.items():
            if button.get_active():
                return provider
        return "GitHub"

    def on_provider_changed(self, button: Gtk.CheckButton) -> None:
        if not button.get_active():
            return
        provider = self.selected_provider()
        self.state["PROVIDER"] = provider
        if provider == "GitHub" and not self.git_user_entry.get_text().strip():
            self.git_user_entry.set_text(DEFAULTS["GITHUB_USER"])
        if provider == "GitLab" and not self.git_user_entry.get_text().strip():
            self.git_user_entry.set_text(self.state["OS_USER"])
        self.git_user_box.set_visible(provider != "Local")
        self.git_user_label.set_text(
            "Bitbucket workspace" if provider == "Bitbucket" else f"{provider} username"
        )
        self.update_repo_preview()
        self.auth_ok = False
        self.lookup_done = False
        if self.current_page() == "Git":
            visible = self.visible_pages()
            self.step_label.set_text(f"Step {visible.index('Git') + 1} of {len(visible)}: Git")

    def collect_git(self) -> bool:
        provider = self.selected_provider()
        git_user = self.git_user_entry.get_text().strip()
        if provider == "Local":
            git_user = ""
        elif not git_user:
            if provider == "GitHub":
                git_user = DEFAULTS["GITHUB_USER"]
            elif provider == "GitLab":
                git_user = self.state["OS_USER"]
            else:
                return False
        self.state["PROVIDER"] = provider
        self.state["GIT_USER"] = git_user
        self.state["GIT_EMAIL"] = self.git_email_entry.get_text().strip() or DEFAULTS["GIT_EMAIL"]
        self.state["GIT_FULLNAME"] = self.git_name_entry.get_text().strip() or DEFAULTS["GIT_FULLNAME"]
        self.lookup_done = False
        return True

    def repo_name(self) -> str:
        return f"nixos-config-{self.state['HOSTNAME']}"

    def repo_url(self) -> str:
        if self.state["PROVIDER"] == "Local":
            return f"local:{self.repo_name()}"
        return f"git@{provider_base_url(self.state['PROVIDER'])}:{self.state['GIT_USER']}/{self.repo_name()}.git"

    def update_repo_preview(self) -> None:
        hostname = self.host_entry.get_text().strip() or self.state["HOSTNAME"]
        provider = self.selected_provider()
        if provider == "Local":
            self.repo_preview.set_text(
                f"Repository: nixos-config-{hostname}\nStored only on this machine."
            )
            return
        git_user = self.git_user_entry.get_text().strip() or self.state["GIT_USER"]
        self.repo_preview.set_text(
            f"Repository: nixos-config-{hostname}\nURL: git@{provider_base_url(provider)}:{git_user}/nixos-config-{hostname}.git"
        )

    def prepare_ssh_page(self) -> None:
        provider = self.state["PROVIDER"]
        self.github_button.set_visible(provider == "GitHub")
        self.pubkey_qr_box.set_visible(provider in ("GitLab", "Bitbucket"))
        self.bitbucket_qr_box.set_visible(provider == "Bitbucket")
        self.qr_box.set_visible(provider in ("GitLab", "Bitbucket"))
        if provider == "Bitbucket":
            try:
                write_qr(BITBUCKET_SSH_KEYS_URL, BITBUCKET_QR_PATH)
                self.bitbucket_qr.set_filename(str(BITBUCKET_QR_PATH))
            except (OSError, subprocess.CalledProcessError) as error:
                self.ssh_status.set_text(f"Could not create the Bitbucket QR code: {error}")
        self.ssh_status.set_text("Generating SSH key...")
        self.auth_poll_id += 1
        poll_id = self.auth_poll_id
        threading.Thread(target=self.ensure_key_and_poll, args=(poll_id,), daemon=True).start()

    def ensure_key_and_poll(self, poll_id: int) -> None:
        try:
            result = run_backend(["ensure-key", self.state["OS_USER"], self.state["HOSTNAME"]])
            info = parse_kv(result.stdout)
            GLib.idle_add(self.show_key_info, info)
            run_backend(["configure-git", self.state["GIT_EMAIL"], self.state["GIT_FULLNAME"]])
            self.poll_auth(poll_id)
        except subprocess.CalledProcessError as error:
            GLib.idle_add(self.ssh_status.set_text, error.stderr or str(error))

    def show_key_info(self, info: dict[str, str]) -> None:
        pubkey = info.get("PUBKEY", "")
        buffer = self.pubkey_view.get_buffer()
        buffer.set_text(pubkey)
        self.fingerprint_label.set_text(info.get("FINGERPRINT", ""))
        if self.state["PROVIDER"] in ("GitLab", "Bitbucket") and pubkey:
            try:
                write_qr(pubkey, PUBKEY_QR_PATH)
                self.pubkey_qr.set_filename(str(PUBKEY_QR_PATH))
            except (OSError, subprocess.CalledProcessError) as error:
                self.ssh_status.set_text(f"Could not create the public key QR code: {error}")
                return
        self.ssh_status.set_text("Add the key to the Git account. Waiting for authentication...")

    def poll_auth(self, poll_id: int) -> None:
        base_url = provider_base_url(self.state["PROVIDER"])
        while poll_id == self.auth_poll_id and not self.auth_ok:
            result = run_backend(["check-auth", self.state["PROVIDER"], base_url], check=False)
            if result.returncode == 0:
                self.auth_ok = True
                GLib.idle_add(self.ssh_status.set_text, "Git authentication succeeded.")
                return
            GLib.idle_add(
                self.ssh_status.set_text,
                "Waiting for Git authentication. Add the key, then leave this screen open.",
            )
            threading.Event().wait(5)

    def copy_public_key(self, *_args) -> None:
        buffer = self.pubkey_view.get_buffer()
        text = buffer.get_text(buffer.get_start_iter(), buffer.get_end_iter(), True)
        clipboard = Gdk.Display.get_default().get_clipboard()
        clipboard.set(text)

    def start_github_login(self, *_args) -> None:
        if self.github_login_started:
            return
        self.github_login_started = True
        threading.Thread(target=self.github_login_worker, daemon=True).start()

    def github_login_worker(self) -> None:
        env = os.environ.copy()
        env["BROWSER"] = "false"
        process = subprocess.Popen(
            [
                "gh",
                "auth",
                "login",
                "--git-protocol",
                "ssh",
                "--hostname",
                "github.com",
                "--scopes",
                "repo,write:public_key",
                "--skip-ssh-key",
                "--web",
            ],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            env=env,
        )
        assert process.stdin is not None
        assert process.stdout is not None
        process.stdin.write("\n")
        process.stdin.flush()
        output_lines: list[str] = []
        for line in process.stdout:
            output_lines.append(line.rstrip())
            GLib.idle_add(self.github_code.set_text, "\n".join(output_lines[-8:]))
        process.wait()
        if process.returncode == 0:
            pubkey = Path.home() / ".ssh" / "id_ed25519.pub"
            subprocess.run(
                ["gh", "ssh-key", "add", str(pubkey), "--title", f"host-{self.state['HOSTNAME']}"],
                check=False,
            )

    def refresh_disks(self) -> None:
        result = run_backend(["disks"], check=False)
        disks = [line.strip() for line in result.stdout.splitlines() if line.strip()]
        self.disk_choices = disks
        model_items = disks or ["No disks found"]
        self.disk_dropdown.set_model(Gtk.StringList.new(model_items))
        if disks:
            self.disk_dropdown.set_selected(0)
        self.update_disk_details()

    def update_disk_details(self) -> None:
        if not getattr(self, "disk_choices", None):
            self.disk_details.set_text("No disk selected.")
            return
        selected = self.disk_dropdown.get_selected()
        if selected >= len(self.disk_choices):
            self.disk_details.set_text("No disk selected.")
            return
        self.disk_details.set_text(self.disk_choices[selected])

    def on_encrypt_toggled(self, button: Gtk.CheckButton) -> None:
        self.disk_pass_box.set_visible(button.get_active())

    def collect_disk(self) -> bool:
        if not getattr(self, "disk_choices", None):
            return False
        selected = self.disk_dropdown.get_selected()
        disk_info = self.disk_choices[selected]
        self.state["DISK"] = disk_info.split()[0]
        self.state["DISK_LABEL"] = disk_info
        self.state["ENCRYPT"] = self.encrypt_switch.get_active()
        if self.state["ENCRYPT"]:
            self.state["DISK_PASS"] = self.disk_pass_entry.get_text() or DEFAULTS["DISK_PASS"]
        else:
            self.state["DISK_PASS"] = ""
        return True

    def prepare_modules_page(self) -> None:
        self.lookup_done = False
        self.module_status.set_text("Looking up the host repository...")
        threading.Thread(target=self.lookup_modules, daemon=True).start()

    def lookup_modules(self) -> None:
        dest = f"/tmp/{self.repo_name()}"
        if self.state["PROVIDER"] == "Local":
            lookup_args = ["lookup", "--local", "--dest", dest]
        else:
            lookup_args = ["lookup", "--repo-url", self.repo_url(), "--dest", dest]
        result = run_backend(lookup_args, check=False)
        info = parse_kv(result.stdout)
        status = info.get("STATUS", "missing")
        modules = [item for item in info.get("MODULES", "").split() if item]
        if status == "missing" and self.state["PROVIDER"] not in ("GitHub", "Local"):
            GLib.idle_add(
                self.module_status.set_text,
                f"Repository {self.repo_name()} was not found. Create the empty private repository, then return to this screen.",
            )
            GLib.idle_add(self.apply_module_selection, [])
            self.lookup_done = False
            return
        self.state["REPO_STATUS"] = status
        self.lookup_done = True
        if status == "ready":
            message = "Existing host repository found. Public modules from that repository are selected."
        elif status == "empty":
            message = "The host repository exists but has no flake.nix. No optional modules are selected."
        elif self.state["PROVIDER"] == "Local":
            message = "Local install. No saved host repository is available, so no optional modules are selected."
        else:
            message = "No host repository yet. No optional modules are selected."
        GLib.idle_add(self.module_status.set_text, message)
        GLib.idle_add(self.apply_module_selection, modules)

    def apply_module_selection(self, modules: list[str]) -> None:
        for name, check in self.module_checks.items():
            check.set_active(name in modules)

    def collect_modules(self) -> None:
        self.state["MODULES"] = [name for name, check in self.module_checks.items() if check.get_active()]

    def refresh_review(self) -> None:
        modules = " ".join(self.state["MODULES"]) or "(none)"
        encryption = "on" if self.state["ENCRYPT"] else "off"
        self.review_label.set_text(
            "\n".join(
                [
                    f"User: {self.state['OS_USER']}",
                    f"Hostname: {self.state['HOSTNAME']}",
                    f"Provider: {self.state['PROVIDER']}",
                    *(
                        [f"Repository: {self.repo_name()} (local)"]
                        if self.state["PROVIDER"] == "Local"
                        else [
                            f"Git account: {self.state['GIT_USER']}",
                            f"Repository: {self.repo_url()}",
                        ]
                    ),
                    f"Disk: {self.state.get('DISK_LABEL') or '/dev/' + self.state['DISK']}",
                    f"Encryption: {encryption}",
                    "The selected disk will be erased.",
                    f"Modules: core {modules}",
                ]
            )
        )

    def write_answers(self) -> None:
        values = {
            "OS_USER": self.state["OS_USER"],
            "USER_PASS": self.state["USER_PASS"],
            "HOSTNAME": self.state["HOSTNAME"],
            "PROVIDER": self.state["PROVIDER"],
            "GIT_USER": self.state["GIT_USER"],
            "GIT_EMAIL": self.state["GIT_EMAIL"],
            "GIT_FULLNAME": self.state["GIT_FULLNAME"],
            "DISK": self.state["DISK"],
            "ENCRYPT": "true" if self.state["ENCRYPT"] else "false",
            "DISK_PASS": self.state["DISK_PASS"],
            "MODULES": " ".join(self.state["MODULES"]),
        }
        lines = [f"{key}={shlex.quote(value)}" for key, value in values.items()]
        ANSWERS_PATH.write_text("\n".join(lines) + "\n", encoding="utf-8")
        os.chmod(ANSWERS_PATH, 0o600)

    def start_install(self) -> None:
        if not self.lookup_done and self.state["PROVIDER"] not in ("GitHub", "Local"):
            self.show_page(5)
            return
        self.write_answers()
        self.show_page(7)
        self.install_running = True
        self.progress_status.set_text("Installation running...")
        self.append_log("Starting install backend...\n")
        threading.Thread(target=self.install_worker, daemon=True).start()

    def install_worker(self) -> None:
        process = subprocess.Popen(
            [BACKEND, "install", "--answers", str(ANSWERS_PATH)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        assert process.stdout is not None
        for line in process.stdout:
            GLib.idle_add(self.append_log, line)
        code = process.wait()
        GLib.idle_add(self.finish_install, code)

    def append_log(self, text: str) -> None:
        buffer = self.log_view.get_buffer()
        buffer.insert(buffer.get_end_iter(), text)
        mark = buffer.create_mark(None, buffer.get_end_iter(), False)
        self.log_view.scroll_to_mark(mark, 0.0, True, 0.0, 1.0)

    def finish_install(self, code: int) -> None:
        self.install_running = False
        if code == 0:
            self.progress_status.set_text("Installation finished. You can reboot.")
            self.reboot_button.set_sensitive(True)
        else:
            self.progress_status.set_text("Installation failed. See the log below.")
            self.back_button.set_sensitive(True)


def main() -> None:
    app = InstallerWizard()
    app.run(None)


if __name__ == "__main__":
    main()
