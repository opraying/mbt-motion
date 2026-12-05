///|
/// A runnable example: a scene, a scripted event trace that shows it off,
/// and how long one pass of the script lasts.
pub struct Example {
  name : String
  about : String
  scene : @motion.Scene
  script : Array[@motion.Event]
  cycle : Double
}

///|
pub fn all() -> Array[Example] {
  [
    toggle_example(),
    checkmark_example(),
    gallery_example(),
    lab_example(),
    voice_orb_example(),
    glass_card_example(),
    onboarding_example(),
    like_example(),
    loader_example(),
    tabs_example(),
    ring_example(),
    download_example(),
    notifications_example(),
    confetti_example(),
    skeleton_example(),
  ]
}

///|
pub fn find(name : String) -> Example? {
  for e in all() {
    if e.name == name {
      return Some(e)
    }
  }
  None
}
