"""Systemd hardening of the long-running units (OPERATIONS.md §3.22), checked on the files.

A unit file is only exercised in production: these guards keep the hardening block, and the
Celery pool choice, from being lost in a later edit.
"""

import unittest
from pathlib import Path


def _repo_root():
    for parent in Path(__file__).resolve().parents:
        if (parent / ".git").exists():
            return parent
    raise RuntimeError("repository root not found")


UNITS_DIR = _repo_root() / "deploy/systemd"
UNITS = ['pushit-gunicorn', 'pushit-celery', 'pushit-celery-beat']
SOLO_CELERY = []
DIRECTIVES = ['NoNewPrivileges=yes', 'PrivateTmp=yes', 'ProtectSystem=full', 'ProtectKernelTunables=yes', 'ProtectControlGroups=yes', 'RestrictSUIDSGID=yes']


def read(unit):
    return (UNITS_DIR / f"{unit}.service").read_text(encoding="utf-8")


class OwnUserTests(unittest.TestCase):
    """The site no longer shares the `django` user of the others (OPERATIONS.md §3.31)."""

    def test_nothing_runs_as_django(self):
        root = _repo_root()
        for path in [*(root / "deploy").rglob("*"), root / ".github/workflows/deploy.yml"]:
            if path.is_file():
                text = path.read_text(encoding="utf-8")
                for left in ("/var/www/django_websites", "sudo -u django", "User=django\n", "django:www-data"):
                    self.assertNotIn(left, text, (path.name, left))


class SystemdHardeningTests(unittest.TestCase):
    def test_every_long_running_unit_is_hardened(self):
        for unit in UNITS:
            text = read(unit)
            for directive in DIRECTIVES:
                self.assertIn(directive, text, (unit, directive))
            # strict would make /var/www read-only: media, beat schedule, collectstatic break.
            self.assertNotIn("ProtectSystem=strict", text.splitlines(), unit)

    def test_no_unit_calls_sudo(self):
        """NoNewPrivileges=yes kills sudo inside the unit."""
        for unit in UNITS:
            for line in read(unit).splitlines():
                if line.startswith("Exec"):
                    self.assertNotIn("sudo", line, unit)

    def test_celery_pool_matches_the_tasks(self):
        for unit in SOLO_CELERY:
            text = read(unit)
            self.assertIn("--pool=solo", text, unit)
            self.assertNotIn("--concurrency", text, unit)
