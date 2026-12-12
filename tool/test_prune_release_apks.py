"""Tests for plan_deletions in prune_release_apks.py.

Run: python3 -m unittest tool/test_prune_release_apks.py
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))

from prune_release_apks import plan_deletions  # noqa: E402


def release(n, draft=False):
    """Release v0.8.<n>, created on day <n>, with one APK."""
    return {
        "tag_name": f"v0.8.{n}",
        "created_at": f"2026-01-{n:02d}T00:00:00Z",
        "draft": draft,
        "assets": [{"name": f"morow-0.8.{n}.apk", "id": n}],
    }


def deleted_tags(deletions):
    return sorted(r["tag_name"] for r, _ in deletions)


class PlanDeletionsTest(unittest.TestCase):
    def test_keeps_newest_five(self):
        releases = [release(n) for n in range(1, 8)]
        got = plan_deletions(releases, 5, "v0.8.7", set(), [".apk"])
        self.assertEqual(deleted_tags(got), ["v0.8.1", "v0.8.2"])

    def test_current_tag_missing_from_list_takes_a_place(self):
        # v0.8.8 was just created but the list doesn't show it yet.
        releases = [release(n) for n in range(1, 8)]
        got = plan_deletions(releases, 5, "v0.8.8", set(), [".apk"])
        self.assertEqual(deleted_tags(got), ["v0.8.1", "v0.8.2", "v0.8.3"])

    def test_keep_forever_and_drafts_untouched(self):
        releases = [release(n) for n in range(1, 8)] + [release(9, draft=True)]
        got = plan_deletions(releases, 5, "v0.8.7", {"v0.8.1"}, [".apk"])
        self.assertEqual(deleted_tags(got), ["v0.8.2"])


if __name__ == "__main__":
    unittest.main()
