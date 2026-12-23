// Standalone accessory process. The production daemon ignores accessory
// windows with a nonstandard AX subrole. Never activate or accept clicks.
import AppKit

let app = NSApplication.shared
precondition(app.setActivationPolicy(.accessory))
var panels = [NSPanel]()
for index in 1...4 {
  let panel = NSPanel(
    contentRect: NSRect(x: 40, y: 50, width: 220, height: 140),
    styleMask: [.titled, .resizable, .utilityWindow, .nonactivatingPanel],
    backing: .buffered, defer: false)
  panel.title = "swm live test \(index)"
  panel.setAccessibilitySubrole(.floatingWindow)
  panel.hidesOnDeactivate = false
  panel.ignoresMouseEvents = true
  panel.hasShadow = false
  panel.alphaValue = 0.01
  panel.animationBehavior = .none
  panel.orderFrontRegardless()
  panels.append(panel)
}
// Exit even if the test process crashes or its parent disappears.
let parent = getppid()
let deadline = Date().addingTimeInterval(90)
Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
  if getppid() != parent || Date() >= deadline { exit(0) }
}
app.run()
