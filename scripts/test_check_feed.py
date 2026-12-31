"""Offline release checks for Sparkle feeds."""
from pathlib import Path
import subprocess
import sys
import unittest

SCRIPT = Path(__file__).with_name("check-feed.py")
MODERN = """<item><sparkle:version> 233 </sparkle:version>
<sparkle:shortVersionString>1.10.0-beta.2</sparkle:shortVersionString>
<description><![CDATA[<sparkle:version>999</sparkle:version>]]></description>
<enclosure url="https://example.com/app.zip"/></item>"""
LEGACY = """<item><enclosure sparkle:version="222" sparkle:shortVersionString="1.9.1"/></item>"""


def feed(items):
    return f'<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>{items}</channel></rss>'


def check(xml, build="234"):
    return subprocess.run([sys.executable, SCRIPT, build], input=xml, text=True, capture_output=True)


class FeedTests(unittest.TestCase):
    def test_compares_versions_numerically_in_any_order(self):
        for items in (MODERN + LEGACY, LEGACY + MODERN):
            result = check(feed(items))
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), "1.10.0")

    def test_rejects_reused_or_lower_builds(self):
        for build in ("232", "233", "0", "", "234.1"):
            self.assertNotEqual(check(feed(MODERN + LEGACY), build).returncode, 0)
        self.assertNotEqual(check(feed(LEGACY), "222").returncode, 0)

    def test_rejects_unreadable_or_incomplete_feeds(self):
        for xml in ("", "<rss>", "<html/>", feed(""), feed(MODERN + "<item/>"),
                    feed(MODERN.replace("233", "23<x/>4")), feed(MODERN.replace("233", "bad")), feed(LEGACY.replace("1.9.1", "unknown")),
                    feed(MODERN.replace("<enclosure ", '<enclosure sparkle:version="22" '))):
            with self.subTest(xml=xml):
                self.assertNotEqual(check(xml).returncode, 0)


if __name__ == "__main__":
    unittest.main()
