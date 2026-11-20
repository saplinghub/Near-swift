import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 运行日志 Section（包含日志查看器、打开日志目录、一键复制、导出文本文件与清空日志）
struct SettingsLogSection: View {
    @ObservedObject var logManager = LogManager.shared
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "terminal.fill")
                    .foregroundColor(.nearPrimary)
                Text("运行日志 (Debug)")
                    .font(.headline)
                    .foregroundColor(.nearTextPrimary)
                Spacer()
                
                Button(action: {
                    NSWorkspace.shared.open(logManager.logDirectory)
                }) {
                    Label("打开目录", systemImage: "folder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.nearPrimary.opacity(0.1))
                .cornerRadius(6)
                
                Button(action: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logManager.logs, forType: .string)
                }) {
                    Label("复制", systemImage: "doc.on.doc")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.nearPrimary.opacity(0.1))
                .cornerRadius(6)
            }
            
            ScrollView {
                Text(logManager.logs.isEmpty ? "暂无日志数据..." : logManager.logs)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.nearTextPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .textSelection(.enabled)
            }
            .frame(height: 350)
            .background(Color(hex: "#F8FAFC"))
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.nearTextSecondary.opacity(0.1), lineWidth: 1))
            
            HStack(spacing: 12) {
                Button(action: {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.plainText]
                    panel.nameFieldStringValue = "near_weather_logs.txt"
                    if panel.runModal() == .OK, let url = panel.url {
                        try? logManager.logs.write(to: url, atomically: true, encoding: .utf8)
                    }
                }) {
                    Label("导出日志", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .frame(height: 36)
                .background(Color.white)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.nearTextSecondary.opacity(0.2), lineWidth: 1))
                
                Button(action: { logManager.clear() }) {
                    Label("清空日志", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .frame(height: 36)
                .background(Color.red.opacity(0.1))
                .foregroundColor(.red)
                .cornerRadius(8)
            }
        }
    }
}
