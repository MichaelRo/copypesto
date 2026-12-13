// SPDX-License-Identifier: MIT
import Foundation

let delegate = ImageDecoderService()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
RunLoop.main.run()
