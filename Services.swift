import AppKit
import ServiceManagement
import Darwin

enum LoginAgent {
    static let label = "local.a1707.fancontrol.login"
    static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents")
    static let plist = directory.appendingPathComponent(label + ".plist")
    static var enabled: Bool { FileManager.default.fileExists(atPath:plist.path) }

    static func setEnabled(_ enabled: Bool) throws {
        let files = FileManager.default
        if enabled {
            try files.createDirectory(at:directory,withIntermediateDirectories:true)
            let config: [String:Any] = [
                "Label":label,
                "ProgramArguments":["/usr/bin/open","-gj",Bundle.main.bundlePath,"--args","--login"],
                "RunAtLoad":true,
                "LimitLoadToSessionType":"Aqua"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList:config,format:.xml,options:0)
            if (try? Data(contentsOf:plist)) != data {
                try data.write(to:plist,options:.atomic)
            }
        } else if self.enabled {
            try files.removeItem(at:plist)
        }
    }
}

enum FanService {
    static let label = "local.a1707.fancontrol.writer"
    static let executable = "/Library/PrivilegedHelperTools/" + label
    static let plist = "/Library/LaunchDaemons/" + label + ".plist"
    static let socketPath = "/var/run/" + label + ".sock"

    static var installed: Bool { FileManager.default.fileExists(atPath:plist) }

    static func connect() throws -> Int32 {
        let fd = socket(AF_UNIX,SOCK_STREAM,0)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of:&address.sun_path) { $0.copyBytes(from:socketPath.utf8) }
        let result = withUnsafePointer(to:&address) {
            $0.withMemoryRebound(to:sockaddr.self,capacity:1) {
                Darwin.connect(fd,$0,socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        var uid: uid_t = 1
        var gid: gid_t = 1
        guard result == 0, getpeereid(fd,&uid,&gid) == 0, uid == 0 else {
            close(fd)
            throw POSIXError(.ECONNREFUSED)
        }
        return fd
    }

    // Only the app's fixed service definition is written as root.
    static var definition: String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0">
        <dict>
            <key>Label</key><string>\(label)</string>
            <key>ProgramArguments</key>
            <array><string>\(executable)</string><string>\(getuid())</string></array>
            <key>Sockets</key>
            <dict><key>FanControl</key><dict>
                <key>SockPathName</key><string>\(socketPath)</string>
                <key>SockPathMode</key><integer>438</integer>
            </dict></dict>
        </dict>
        </plist>
        """
    }

    static func changeInstallation(install: Bool, completion: @escaping (Bool) -> Void) {
        let source = Bundle.main.bundlePath + "/Contents/MacOS/FanWriter"
        let escaped = "'" + source.replacingOccurrences(of:"'",with:"'\\''") + "'"
        let command: String
        if install {
            command = """
            set -e
            /usr/bin/install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
            /usr/bin/install -o root -g wheel -m 755 \(escaped) \(executable)
            /usr/bin/printf '%s' '\(definition)' > \(plist)
            /bin/chmod 644 \(plist)
            /bin/launchctl bootstrap system \(plist)
            """
        } else {
            command = """
            set -e
            /bin/launchctl bootout system/\(label)
            /bin/rm -f \(plist) \(executable)
            """
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
        process.arguments = ["-e","on run argv","-e","do shell script (item 1 of argv) with administrator privileges",
                             "-e","end run",command]
        process.terminationHandler = { task in
            DispatchQueue.main.async { completion(task.terminationStatus == 0) }
        }
        do { try process.run() } catch { completion(false) }
    }
}
