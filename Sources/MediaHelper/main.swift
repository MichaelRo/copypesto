// SPDX-License-Identifier: MIT
import Foundation

let delegate = MediaHelperService()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
dispatchMain()
