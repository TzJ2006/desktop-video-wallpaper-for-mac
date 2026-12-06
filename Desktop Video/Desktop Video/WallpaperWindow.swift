//
//  WallpaperWindow.swift
//  desktop video
//
//  Created by 汤子嘉 on 3/25/25.
//

import Cocoa

@MainActor
final class WallpaperWindow: NSWindow {
    var allowsBecomeKey: Bool = false
    override var canBecomeKey: Bool { allowsBecomeKey }
    override var canBecomeMain: Bool { false }
}
