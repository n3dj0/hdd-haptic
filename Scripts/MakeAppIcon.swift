import Foundation

// Run from the project root: swift Scripts/MakeAppIcon.swift
// Rebuilds flat vector artwork only. Open HDDHaptic/AppIcon.icon in Apple's
// Icon Composer to edit the Liquid Glass material and export a rendered preview.
// No lighting, shadows, highlights, or corner masks are baked into these layers.
let output = URL(fileURLWithPath: "Design/AppIcon", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let layers = [
    "Drive Enclosure.svg": """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
      <path fill="#008FFF" d="M234 506 303 334C319 295 353 276 398 276H626C671 276 705 295 721 334L790 506C769 495 746 490 720 490H304C278 490 255 495 234 506Z"/>
    </svg>
    """,
    "Drive Face.svg": """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
      <path fill="#009DFF" fill-rule="evenodd" d="M304 526H720A108 108 0 0 1 720 742H304A108 108 0 0 1 304 526ZM446 588A16 16 0 0 0 430 604V664A16 16 0 0 0 462 664V604A16 16 0 0 0 446 588ZM512 588A16 16 0 0 0 496 604V664A16 16 0 0 0 528 664V604A16 16 0 0 0 512 588ZM578 588A16 16 0 0 0 562 604V664A16 16 0 0 0 594 664V604A16 16 0 0 0 578 588ZM644 588A16 16 0 0 0 628 604V664A16 16 0 0 0 660 664V604A16 16 0 0 0 644 588ZM710 588A16 16 0 0 0 694 604V664A16 16 0 0 0 726 664V604A16 16 0 0 0 710 588Z"/>
    </svg>
    """
]

for (name, svg) in layers {
    try svg.write(to: output.appendingPathComponent(name), atomically: true, encoding: .utf8)
}
print("Rebuilt Icon Composer artwork in \(output.path)")
