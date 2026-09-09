import Foundation
import AppKit

/// 全局崩溃与未捕获异常监控处理器
final class CrashHandler {
    
    private static var isSetup = false
    
    /// 初始化全局崩溃监控
    static func setup() {
        guard !isSetup else { return }
        isSetup = true
        
        // 1. 注册 Cocoa/Objective-C 未捕获异常拦截器
        NSSetUncaughtExceptionHandler { exception in
            CrashHandler.handleException(exception)
        }
        
        // 2. 注册常见致命 Unix 信号拦截器
        setupSignalHandlers()
        
        Logger.shared.log("[CrashHandler] 全局异常与崩溃守护机制已就绪")
    }
    
    private static func handleException(_ exception: NSException) {
        let name = exception.name.rawValue
        let reason = exception.reason ?? "未知异常原因"
        let userInfo = exception.userInfo?.description ?? "{}"
        let callStack = exception.callStackSymbols.joined(separator: "\n")
        
        let crashMessage = """
        \n==================== [CRASH / UNCAUGHT EXCEPTION] ====================
        Time: \(Date())
        Name: \(name)
        Reason: \(reason)
        UserInfo: \(userInfo)
        CallStack:
        \(callStack)
        ======================================================================\n
        """
        
        // 打印并落盘
        print(crashMessage)
        writeCrashLogDirectly(crashMessage)
        LogManager.shared.append("[FATAL CRASH] \(name): \(reason)")
    }
    
    private static func setupSignalHandlers() {
        let signals = [SIGABRT, SIGILL, SIGSEGV, SIGFPE, SIGBUS, SIGTRAP]
        for sig in signals {
            signal(sig) { signalCode in
                let signalName: String
                switch signalCode {
                case SIGABRT: signalName = "SIGABRT (Abort)"
                case SIGILL: signalName = "SIGILL (Illegal Instruction)"
                case SIGSEGV: signalName = "SIGSEGV (Segmentation Fault)"
                case SIGFPE: signalName = "SIGFPE (Floating Point Exception)"
                case SIGBUS: signalName = "SIGBUS (Bus Error)"
                case SIGTRAP: signalName = "SIGTRAP (Trace/Breakpoint Trap)"
                default: signalName = "Signal \(signalCode)"
                }
                
                let callStack = Thread.callStackSymbols.joined(separator: "\n")
                let crashMessage = """
                \n==================== [FATAL SIGNAL CRASH: \(signalName)] ====================
                Time: \(Date())
                Signal: \(signalCode) (\(signalName))
                CallStack:
                \(callStack)
                ============================================================================\n
                """
                
                print(crashMessage)
                CrashHandler.writeCrashLogDirectly(crashMessage)
                
                // 恢复默认信号处理并重新抛出以允许系统生成 crash report（若需要）
                signal(signalCode, SIG_DFL)
                raise(signalCode)
            }
        }
    }
    
    /// 直接紧急写盘，避开死锁与异步
    static func writeCrashLogDirectly(_ message: String) {
        guard let data = message.data(using: .utf8) else { return }
        
        let fileManager = FileManager.default
        let urls = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        guard let appSupportDir = urls.first?.appendingPathComponent("Near-Swift") else { return }
        let logDir = appSupportDir.appendingPathComponent("Logs")
        
        if !fileManager.fileExists(atPath: logDir.path) {
            try? fileManager.createDirectory(at: logDir, withIntermediateDirectories: true)
        }
        
        let crashFile = logDir.appendingPathComponent("crash.log")
        if fileManager.fileExists(atPath: crashFile.path) {
            if let handle = try? FileHandle(forWritingTo: crashFile) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.synchronize()
                handle.closeFile()
            }
        } else {
            try? data.write(to: crashFile, options: .atomic)
        }
    }
}
