name = "opraying/motion-ui-native"

version = "0.2.1"

repository = "https://github.com/opraying/mbt-motion"

readme = "../../README.md"

license = "Apache-2.0"

keywords = [
  "motion",
  "animation",
  "core-animation",
  "appkit",
  "ui-native",
  "flip",
  "moonbit",
]

preferred_target = "native"

supported_targets = "native+js"

description = "Core Animation UI Motion & Scene widget bridge for opraying/ui-native (AppKit MotionOps compositor delegation, matched_geometry, retire lifecycle, and ProMotion display-link MotionHost)"

import {
  "opraying/motion@0.2.1",
  "opraying/motion-apple@0.2.1",
  "opraying/motion-web@0.2.1",
  "opraying/objc2@0.2.13",
  "opraying/js@0.2.2",
  "opraying/ui-native@0.8.9",
  "opraying/ui@0.5.2",
  "opraying/reactive@0.1.2",
  "opraying/taffy@0.3.3",
  "opraying/fabric@0.4.6",
  "opraying/tailwind@0.3.5",
}
