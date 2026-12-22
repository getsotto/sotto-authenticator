#!/usr/bin/env python3
"""Check that the Android save screen offers the 16,385-byte verification sample.

The Compose screen cannot run in this checkout, so this checks the Kotlin source:
the sample is declared with the expected name, bytes and label, each button
launches the picker with its own sample, and the pattern hashes to the value
documented in issue #231.
"""

import hashlib
import re
import sys
from pathlib import Path

SOURCE = Path(__file__).resolve().parent.parent / (
    "apps/android/app/src/main/java/dev/getsotto/authenticator/DocumentSaveExperiment.kt"
)
EXPECTED_SHA256 = "0000baf2684790c1122339755831010d032e896ce376a38e20106fcdd0a5517c"


def require(pattern: str, text: str, message: str) -> None:
    if re.search(pattern, text, re.DOTALL) is None:
        raise AssertionError(message)


def main() -> int:
    text = SOURCE.read_text(encoding="utf-8")

    require(
        r'SaveSample\(\s*fileName = "sotto-test-document-16385\.bin",\s*'
        r"bytes = ByteArray\(16_385\) \{ it\.toByte\(\) \},\s*"
        r'label = "Save 16,385-byte test document",',
        text,
        "16,385-byte sample is not declared in SAVE_SAMPLES",
    )
    require(
        r"for \(sample in SAVE_SAMPLES\)\s*\{.*?picker\.launch\(sample\.fileName\).*?Text\(sample\.label\)",
        text,
        "save buttons do not launch the picker with each sample's file name",
    )
    require(
        r"bytes = sample\.bytes,",
        text,
        "verification does not write the selected sample's bytes",
    )

    pattern = bytes(i % 256 for i in range(16_385))
    digest = hashlib.sha256(pattern).hexdigest()
    if digest != EXPECTED_SHA256:
        raise AssertionError(
            f"16,385-byte pattern hashes to {digest}, expected {EXPECTED_SHA256}"
        )

    print("android document save samples: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
