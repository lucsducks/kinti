//
//  AgentPlaces.swift
//  BoringNotchXPCHelper
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The parts of going back to an agent the sandboxed app cannot do itself.
//  What it is asked for comes from a file, so nothing in it is ever run.
//

import AppKit

enum AgentPlaces {
    /// Opens a Finder window on it. Never the folder itself as a document,
    /// which would start an app if it were one.
    static func showFolder(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else { return false }
        return NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    /// `orca terminal switch`, from the copy of Orca that runs.
    static func showOrcaTerminal(_ handle: String) -> Bool {
        guard handle.range(of: "^[A-Za-z0-9_][A-Za-z0-9_-]{0,99}$", options: .regularExpression) != nil,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.stablyai.orca").first?.bundleURL
        else { return false }
        let tool = app.appendingPathComponent("Contents/Resources/bin/orca")
        guard FileManager.default.isExecutableFile(atPath: tool.path) else { return false }

        let process = Process(), pipe = Pipe()
        process.executableURL = tool
        process.arguments = ["terminal", "switch", "--terminal", handle, "--json"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        let timeout = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timeout)
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        return process.terminationStatus == 0 && didNavigate(output)
    }

    /// Orca answers a request it only passed on with `navigated: false`.
    static func didNavigate(_ output: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: output) as? [String: Any],
              let result = root["result"] as? [String: Any], let focus = result["focus"] as? [String: Any] else { return false }
        return focus["navigated"] as? Bool == true
    }
}
