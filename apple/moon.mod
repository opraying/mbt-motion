name = "opraying/motion-apple"

version = "0.2.0"

repository = "https://github.com/opraying/mbt-motion"

readme = "../README.md"

license = "Apache-2.0"

keywords = [
  "motion",
  "core-animation",
  "metal",
  "macos",
  "ios",
  "quartzcore",
  "moonbit",
]

preferred_target = "native"

supported_targets = "native"

description = "macOS Core Animation & Metal compositor backend for opraying/motion: native CALayer Stage lowering, presentation-layer verifier, and CABackend for UI transitions"

import {
  "opraying/motion@0.2.0",
  "opraying/objc2@0.2.13",
}
