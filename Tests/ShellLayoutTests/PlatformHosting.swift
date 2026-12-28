//
//  PlatformHosting.swift
//  The hosting controller and font these tests measure with, AppKit's on the Mac and UIKit's on iPad (EMSuiteUI#293).
//

import SwiftUI
#if os(macOS)
import AppKit

typealias PlatformHostingController = NSHostingController
typealias PlatformFont = NSFont
#else
import UIKit

typealias PlatformHostingController = UIHostingController
typealias PlatformFont = UIFont
#endif
