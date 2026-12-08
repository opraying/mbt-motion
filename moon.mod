name = "opraying/motion"

version = "0.3.0"

repository = "https://github.com/opraying/mbt-motion"

readme = "README.md"

license = "Apache-2.0"

keywords = [
  "motion",
  "animation",
  "spring",
  "timeline",
  "state-machine",
  "svg",
  "core-animation",
  "waapi",
  "ui",
  "moonbit",
]

preferred_target = "native"

supported_targets = "native+js"

description = "Unified MoonBit motion library: zero-FFI declarative vector scene/state-machine engine, closed-form spring & Hermite curve fitter, compositor-first UI transition lowering (MotionCore/Curve/Lower/Ui/Widget), Apple Core Animation & Metal backend (MotionCa), Web WAAPI backend (MotionWaapi), and opraying/ui-native bridges (MotionUiNative/Dom/Sampler)"

import {
  "opraying/objc2@0.2.13",
  "opraying/js@0.2.2",
  "opraying/ui@0.5.2",
  "opraying/reactive@0.1.3",
  "opraying/taffy@0.3.4",
  "opraying/tailwind@0.3.6",
  "opraying/fabric@0.5.1",
  "opraying/ui-native@0.8.10",
}
