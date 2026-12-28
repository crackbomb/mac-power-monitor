// Switch bundles atomically on a local volume. A failed swap leaves the
// previously installed application at its original path.
import Darwin
import Foundation

let paths = CommandLine.arguments
let newOnly = paths.count == 4 && paths[3] == "--new-only"
guard paths.count == 3 || newOnly else { exit(2) }
let old = paths[2]
let exists = FileManager.default.fileExists(atPath: old)
let mode = UInt32(exists && !newOnly ? RENAME_SWAP : RENAME_EXCL)
guard renamex_np(paths[1], old, mode) == 0 else {
    perror("安装新版应用失败")
    exit(1)
}
